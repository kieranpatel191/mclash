#!/usr/bin/env python3
"""Isolated real-core fixture for AI Shield dedicated port, telemetry REJECT, and Fail-Closed verification.

Never touches live system proxy or port 27890; uses ephemeral 127.0.0.1 ports only.
"""
import argparse
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import select
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

from mclash_core_smoke import call, read_exact


def drain_unsolicited_ipc(conn: socket.socket) -> None:
    while select.select([conn], [], [], 0)[0]:
        size = struct.unpack('<I', read_exact(conn, 4))[0]
        read_exact(conn, size)


class _QuietThreadingHTTPServer(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        _, exc, _ = sys.exc_info()
        if isinstance(exc, (BrokenPipeError, ConnectionResetError)):
            return
        super().handle_error(request, client_address)


def start_fixture_server(marker: str):
    stats = {'hits': 0, 'hosts': []}
    lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'

        def do_CONNECT(self):
            # Reject HTTPS (:443) background rule-provider / gstatic healthchecks immediately without hanging TLS
            if self.path.endswith(':443') and ('githubusercontent.com' in self.path or 'gstatic.com' in self.path):
                self.send_response(404)
                self.send_header('Content-Length', '0')
                self.send_header('Connection', 'close')
                self.end_headers()
                self.close_connection = True
                return
            with lock:
                stats['hits'] += 1
                stats['hosts'].append(f'CONNECT:{self.path}')
            self.send_response(200)
            self.end_headers()
            self.wfile.flush()
            self.close_connection = False
            self.handle_one_request()

        def do_HEAD(self):
            self.send_response(204)
            self.send_header('Content-Length', '0')
            self.end_headers()

        def do_GET(self):
            host = self.headers.get('Host', '')
            with lock:
                stats['hits'] += 1
                stats['hosts'].append(host)
            body = marker.encode()
            self.send_response(200)
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    server = _QuietThreadingHTTPServer(('127.0.0.1', 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, stats


def reserve_ephemeral_ports(count: int) -> list[int]:
    sockets = []
    ports = []
    try:
        for _ in range(count):
            s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            s.bind(('127.0.0.1', 0))
            port = s.getsockname()[1]
            # Guarantee we never collide with live Clash Verge 7890/27890
            if port in (7890, 7891, 27890):
                s.close()
                s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
                s.bind(('127.0.0.1', 0))
                port = s.getsockname()[1]
            sockets.append(s)
            ports.append(port)
        return ports
    finally:
        for s in sockets:
            s.close()


def probe_via_proxy(proxy_port: int, target_host: str, target_port: int) -> dict:
    last_error = ''
    for attempt in range(3):
        client = http.client.HTTPConnection('127.0.0.1', proxy_port, timeout=8)
        try:
            client.request('GET', f'http://{target_host}:{target_port}/probe')
            resp = client.getresponse()
            body = resp.read().decode(errors='replace')
            if resp.status == 200:
                return {'status': 200, 'body': body}
            return {'status': resp.status, 'body': body}
        except (ConnectionError, http.client.HTTPException, OSError) as exc:
            last_error = str(exc)
            # Connection closed / reset by REJECT adapter is immediate Fail-Closed behavior
            if attempt >= 1:
                return {'status': 502, 'body': '', 'error': last_error}
        finally:
            client.close()
        time.sleep(0.05 * (attempt + 1))
    return {'status': 502, 'body': '', 'error': last_error}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('core', type=Path)
    parser.add_argument('--stdio', action='store_true')
    args = parser.parse_args()

    core = args.core.resolve()
    if os.geteuid() == 0 or core.stat().st_mode & 0o6000:
        raise RuntimeError('Use a non-setuid core and a non-root user')

    (direct_srv, direct_stats), (main_srv, main_stats), (ai_srv, ai_stats) = (
        start_fixture_server('DIRECT'),
        start_fixture_server('MAIN_PROXY'),
        start_fixture_server('AI_EXIT'),
    )
    try:
        with tempfile.TemporaryDirectory(prefix='mclash-ai-shield-') as temporary:
            root = Path(temporary)
            home = root / 'home'
            home.mkdir()
            mixed_port, ai_port = reserve_ephemeral_ports(2)
            config = {
                'mixed-port': mixed_port,
                'bind-address': '127.0.0.1',
                'allow-lan': False,
                'mode': 'rule',
                'ipv6': False,
                'dns': {'enable': False},
                'tun': {'enable': False},
                'geo-auto-update': False,
                'external-controller': '',
                'profile': {'store-selected': False},
                'find-process-mode': 'off',
                'proxies': [
                    {
                        'name': 'General Proxy Node',
                        'type': 'http',
                        'server': '127.0.0.1',
                        'port': main_srv.server_port,
                    },
                    {
                        'name': 'AI Fixture Node',
                        'type': 'http',
                        'server': '127.0.0.1',
                        'port': ai_srv.server_port,
                    },
                ],
                'proxy-groups': [
                    {
                        'name': 'Main',
                        'type': 'select',
                        'proxies': ['General Proxy Node', 'AI Fixture Node', 'DIRECT'],
                    },
                ],
                'rules': ['IP-CIDR,127.0.0.1/32,DIRECT,no-resolve', 'MATCH,Main'],
            }
            (home / 'config.yaml').write_text(json.dumps(config))
            (home / 'profiles').mkdir()
            (home / 'profiles' / '1.yaml').write_text(json.dumps(config))

            with socket.socket(socket.AF_UNIX) as server:
                address = str(root / 'ipc.sock')
                server.bind(address)
                server.listen(1)
                server.settimeout(20)
                process = subprocess.Popen(
                    [str(core), address],
                    cwd=home,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                try:
                    with server.accept()[0] as conn:
                        conn.settimeout(20)
                        assert call(
                            conn,
                            'initClash',
                            json.dumps({'home-dir': str(home), 'version': 1}),
                        )
                        assert (
                            call(
                                conn,
                                'setupConfig',
                                json.dumps({'selected-map': {'Main': 'General Proxy Node'}}),
                            )
                            == ''
                        )
                        assert call(conn, 'startListener')

                        if args.stdio:
                            print(
                                json.dumps(
                                    {
                                        'ready': True,
                                        'home': str(home),
                                        'mixed-port': mixed_port,
                                        'ai-port': ai_port,
                                        'target-port': direct_srv.server_port,
                                    }
                                ),
                                flush=True,
                            )
                            for line in sys.stdin:
                                command = json.loads(line)
                                method = command['method']
                                payload = command.get('data')
                                try:
                                    drain_unsolicited_ipc(conn)
                                    if method == 'probeViaProxy':
                                        data = probe_via_proxy(
                                            int(payload['proxyPort']),
                                            str(payload['host']),
                                            int(payload.get('targetPort', direct_srv.server_port)),
                                        )
                                        drain_unsolicited_ipc(conn)
                                    elif method == 'fixtureStats':
                                        data = {
                                            'directHits': direct_stats['hits'],
                                            'directHosts': list(direct_stats['hosts']),
                                            'mainHits': main_stats['hits'],
                                            'aiHits': ai_stats['hits'],
                                            'aiHosts': list(ai_stats['hosts']),
                                        }
                                    elif method == 'resetStats':
                                        direct_stats['hits'] = 0
                                        direct_stats['hosts'].clear()
                                        main_stats['hits'] = 0
                                        main_stats['hosts'].clear()
                                        ai_stats['hits'] = 0
                                        ai_stats['hosts'].clear()
                                        data = True
                                    else:
                                        data = call(conn, method, payload)
                                    print(json.dumps({'data': data}), flush=True)
                                except Exception as error:
                                    print(json.dumps({'error': str(error)}), flush=True)
                                if method == 'shutdown':
                                    break
                finally:
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait()
    finally:
        direct_srv.shutdown()
        main_srv.shutdown()
        ai_srv.shutdown()


if __name__ == '__main__':
    main()
