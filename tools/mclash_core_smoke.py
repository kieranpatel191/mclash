#!/usr/bin/env python3
"""Exercise the desktop IPC in a disposable home, without TUN or system proxy."""
import argparse
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import tempfile
import time


def read_exact(conn, length):
    data = bytearray()
    while len(data) < length:
        chunk = conn.recv(length - len(data))
        if not chunk:
            raise RuntimeError("Core closed the test connection")
        data.extend(chunk)
    return bytes(data)


def call(conn, method, data=None):
    raw = json.dumps({"id": method, "method": method, "data": data}).encode()
    conn.sendall(struct.pack("<I", len(raw)) + raw)
    while True:
        size = struct.unpack("<I", read_exact(conn, 4))[0]
        assert size <= 32 * 1024 * 1024
        response = json.loads(read_exact(conn, size))
        if response.get("id") == method:
            assert response["code"] == 0, response
            return response["data"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("core", type=Path)
    args = parser.parse_args()
    core = args.core.resolve()
    if os.geteuid() == 0 or core.stat().st_mode & 0o6000:
        raise RuntimeError("Smoke test requires a non-setuid core and non-root user")
    with tempfile.TemporaryDirectory(prefix="mclash-ipc-") as temporary:
        root = Path(temporary)
        home = root / "home"
        home.mkdir()
        nodes = [
            {"name": "JP [A]+", "type": "socks5", "server": "127.0.0.1", "port": 1},
            {"name": "US B", "type": "socks5", "server": "127.0.0.1", "port": 2},
        ]
        (home / "provider.yaml").write_text(json.dumps({"proxies": nodes}))
        config = {
            "mixed-port": 0, "allow-lan": False, "mode": "rule",
            "dns": {"enable": False},
            "tun": {"enable": False, "dns-mode": "native", "auto-detect-interface": True},
            "geo-auto-update": False, "external-controller": "",
            "proxy-providers": {"fixture": {
                "type": "file", "path": "provider.yaml",
            }},
            "proxy-groups": [
                {"name": "Mclash-AI", "type": "select", "use": ["fixture"], "filter": r"^JP \[A\]\+$"},
                {"name": "Manual", "type": "select", "proxies": ["DIRECT", "Mclash-AI"]},
            ],
            "rules": ["DOMAIN,example.invalid,Mclash-AI", "MATCH,Manual"],
        }
        (home / "config.yaml").write_text(json.dumps(config))
        (home / "profiles").mkdir()
        disposable = home / "profiles" / "disposable.yaml"
        disposable.write_text("fixture")
        marker = root / "outside-marker"
        marker.write_text("keep")
        with socket.socket(socket.AF_UNIX) as server:
            address = str(root / "ipc.sock")
            server.bind(address)
            server.listen(1)
            server.settimeout(20)
            process = subprocess.Popen([str(core), address], cwd=home,
                                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            try:
                with server.accept()[0] as conn:
                    conn.settimeout(20)
                    assert call(conn, "initClash", json.dumps({"home-dir": str(home), "version": 1}))
                    assert call(conn, "validateConfig", str(home / "config.yaml")) == ""
                    assert call(conn, "setupConfig", json.dumps({"selected-map": {"Manual": "Mclash-AI"}})) == ""
                    deadline = time.monotonic() + 5.0
                    proxies = call(conn, "getProxies")["proxies"]
                    lane = proxies["Mclash-AI"]
                    while lane["all"] == ["COMPATIBLE"] and time.monotonic() < deadline:
                        time.sleep(0.05)
                        proxies = call(conn, "getProxies")["proxies"]
                        lane = proxies["Mclash-AI"]
                    assert lane["all"] == ["JP [A]+"] and lane["now"] == "JP [A]+", lane
                    assert proxies["Manual"]["now"] == "Mclash-AI"
                    error = call(conn, "changeProxy", json.dumps({"group-name": "Mclash-AI", "proxy-name": "US B"}))
                    assert error, "Out-of-group selection silently succeeded"
                    assert call(conn, "changeProxy", json.dumps({"group-name": "Manual", "proxy-name": "DIRECT"})) == ""
                    assert call(conn, "getProxies")["proxies"]["Manual"]["now"] == "DIRECT"
                    assert call(conn, "updateConfig", json.dumps({
                        "tun": {
                            "enable": False,
                            "device": "Mclash",
                            "stack": "mixed",
                            "dns-mode": "native",
                            "dns-hijack": ["any:53"],
                            "auto-route": True,
                            "route-address": [],
                        }
                    })) == ""
                    (home / "config.yaml").write_text("proxy-groups: [invalid")
                    assert call(conn, "setupConfig", "{}"), "Invalid config was accepted"
                    assert call(conn, "getProxies")["proxies"]["Manual"]["now"] == "DIRECT", "Invalid config replaced working runtime"
                    assert call(conn, "deleteFile", str(marker)) and marker.exists()
                    assert call(conn, "deleteFile", str(disposable)) == "" and not disposable.exists()
                    providers = json.loads(call(conn, "getExternalProviders"))
                    assert any(p["name"] == "fixture" and p["count"] == 2 for p in providers), providers
                    assert call(conn, "shutdown")
                    print(json.dumps({"status": "passed", "provider_only_exact_filter": True,
                                      "legacy_ipc": True, "tun_native_dns_mode": True,
                                      "invalid_selection_rejected": True,
                                      "runtime_direct_reported": True, "delete_scope": True,
                                      "tun_used": False, "system_proxy_changed": False}))
            finally:
                if process.poll() is None:
                    process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)


if __name__ == "__main__":
    main()
