#!/usr/bin/env python3
# -*- coding: utf-8 -*-
#
# flutter_vm_screenshot.py —— 让 Flutter debug 版 app 自渲染出 PNG 截图(零系统权限)
#
# 用途 / 背景:
#   skyMini 是无头 Mac(只能 SSH 进去),系统 `screencapture` 在 SSH 会话下失败
#   (报 "could not create image from display":sshd 不在图形会话域、无 framebuffer、
#    TCC 屏幕录制权限也不会被 SSH 继承)。
#   解决办法是绕开系统截图:mclash 是 Flutter **debug** 版,自带 Dart VM Service。
#   连上它的 VM Service WebSocket,调 `_flutter.screenshot` RPC,让 app 在自己的
#   渲染管线里把当前 UI 渲成一张 PNG 并以 base64 返回。整条链路在 app 进程内完成,
#   不碰系统截图、不需要图形会话、不需要任何 TCC 权限。
#
# 实现说明:
#   只用 Python 标准库的裸 socket 手写最小 WebSocket 客户端(不依赖 websockets 等三方库),
#   方便在任何 python3 环境(包括 skyMini 的 homebrew python3)上直接跑。
#
# 用法:
#   python3 flutter_vm_screenshot.py <PORT> "<TOKEN>"
#   - PORT  :Dart VM service 监听端口(debug 版启动时打印的 http://127.0.0.1:PORT/TOKEN=/)
#   - TOKEN :URI 里那段随机 auth code(就是 PORT 后面、`=/` 之前那一段,含末尾的 `=`)
#   产物:/tmp/home.png
#
# WebSocket 端点:ws://127.0.0.1:<PORT>/<TOKEN>=/ws
#   注意 TOKEN 本身末尾通常自带 `=`(base64 padding),拼路径时直接用即可。
#
# 退出码:成功打印 "WROTE" 并 exit 0;失败打印 "FAILED" 并 exit 1。

import socket, base64, os, json, struct, sys

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 62415
TOKEN = sys.argv[2] if len(sys.argv) > 2 else "_b586J8iWDA="
PATH = "/" + TOKEN + "/ws"   # ws 端点路径,例如 /_b586J8iWDA=/ws
HOST = "127.0.0.1"


def ws_connect(host, port, path):
    """建立 TCP 连接并完成 WebSocket 握手,返回 (socket, 握手后残留的字节)。"""
    s = socket.create_connection((host, port), timeout=15)
    key = base64.b64encode(os.urandom(16)).decode()
    req = (
        f"GET {path} HTTP/1.1\r\n"
        f"Host: {host}:{port}\r\n"
        "Upgrade: websocket\r\n"
        "Connection: Upgrade\r\n"
        f"Sec-WebSocket-Key: {key}\r\n"
        "Sec-WebSocket-Version: 13\r\n\r\n"
    )
    s.sendall(req.encode())
    # 读完握手响应头(直到出现空行分隔)
    buf = b""
    while b"\r\n\r\n" not in buf:
        chunk = s.recv(4096)
        if not chunk:
            raise RuntimeError("handshake closed")
        buf += chunk
    header, _, rest = buf.partition(b"\r\n\r\n")
    if b"101" not in header.split(b"\r\n")[0]:
        # 401/403 多半是 TOKEN 错或缺失
        raise RuntimeError("handshake failed: " + header.decode(errors="replace"))
    return s, rest


def ws_send(s, data):
    """发送一个 masked 的文本帧(客户端帧必须 mask)。"""
    if isinstance(data, str):
        data = data.encode()
    fin_op = 0x81  # FIN + text
    length = len(data)
    mask = os.urandom(4)
    frame = bytearray([fin_op])
    if length < 126:
        frame.append(0x80 | length)
    elif length < 65536:
        frame.append(0x80 | 126)
        frame += struct.pack(">H", length)
    else:
        frame.append(0x80 | 127)
        frame += struct.pack(">Q", length)
    frame += mask
    frame += bytes(b ^ mask[i % 4] for i, b in enumerate(data))
    s.sendall(frame)


def _recv_exact(s, n, pre):
    """确保从 socket 读够 n 字节(pre 为上次多读出来的残留),返回 (这 n 字节, 新残留)。"""
    buf = bytearray(pre)
    while len(buf) < n:
        chunk = s.recv(n - len(buf))
        if not chunk:
            raise RuntimeError("conn closed during recv")
        buf += chunk
    return bytes(buf[:n]), bytes(buf[n:])


def ws_recv(s, leftover=b""):
    """读取一条完整的 WebSocket 消息(自动处理分片),返回 (消息字节, 新残留)。"""
    msg = bytearray()
    pre = leftover
    while True:
        hdr, pre = _recv_exact(s, 2, pre)
        b1, b2 = hdr[0], hdr[1]
        fin = b1 & 0x80
        opcode = b1 & 0x0f
        masked = b2 & 0x80
        length = b2 & 0x7f
        if length == 126:
            ext, pre = _recv_exact(s, 2, pre)
            length = struct.unpack(">H", ext)[0]
        elif length == 127:
            ext, pre = _recv_exact(s, 8, pre)
            length = struct.unpack(">Q", ext)[0]
        mask = b""
        if masked:
            mask, pre = _recv_exact(s, 4, pre)
        payload, pre = _recv_exact(s, length, pre)
        if masked:
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        if opcode == 0x8:  # close 帧
            raise RuntimeError("ws closed by server")
        msg += payload
        if fin:
            return bytes(msg), pre


def rpc(s, leftover, method, params=None, rid=1):
    """发一条 JSON-RPC 请求,循环收消息直到拿到匹配 id 的响应。"""
    req = {"jsonrpc": "2.0", "id": rid, "method": method}
    if params is not None:
        req["params"] = params
    ws_send(s, json.dumps(req))
    while True:
        data, leftover = ws_recv(s, leftover)
        obj = json.loads(data)
        if obj.get("id") == rid:
            return obj, leftover


def main():
    s, leftover = ws_connect(HOST, PORT, PATH)
    print("[ok] ws connected", PATH, file=sys.stderr)

    # getVM -> 拿 isolate id(给 fallback 路径用)
    vm, leftover = rpc(s, leftover, "getVM", rid=1)
    isolates = vm.get("result", {}).get("isolates", [])
    print("[info] isolates:", [i.get("id") for i in isolates], file=sys.stderr)
    iso = isolates[0]["id"] if isolates else None

    wrote = False

    # 1) 首选 _flutter.screenshot:整个视图渲成 PNG,result.screenshot 是 base64
    try:
        r, leftover = rpc(s, leftover, "_flutter.screenshot", rid=2)
        if "result" in r and r["result"].get("screenshot"):
            png = base64.b64decode(r["result"]["screenshot"])
            open("/tmp/home.png", "wb").write(png)
            print("[ok] _flutter.screenshot wrote", len(png), "bytes", file=sys.stderr)
            wrote = True
        else:
            print("[warn] _flutter.screenshot ->", json.dumps(r)[:300], file=sys.stderr)
    except Exception as e:
        print("[err] _flutter.screenshot:", e, file=sys.stderr)

    # 2) fallback:ext.flutter.inspector.screenshot(部分版本/场景下可用)
    if not wrote and iso:
        try:
            params = {"isolateId": iso, "id": "root", "width": 1200, "height": 2000, "maxPixelRatio": 1.0}
            r, leftover = rpc(s, leftover, "ext.flutter.inspector.screenshot", params, rid=3)
            res = r.get("result", {})
            b64 = res.get("data") or res.get("screenshot")
            if b64:
                png = base64.b64decode(b64)
                open("/tmp/home.png", "wb").write(png)
                print("[ok] inspector.screenshot wrote", len(png), "bytes", file=sys.stderr)
                wrote = True
            else:
                print("[warn] inspector.screenshot ->", json.dumps(r)[:400], file=sys.stderr)
        except Exception as e:
            print("[err] inspector.screenshot:", e, file=sys.stderr)

    print("WROTE" if wrote else "FAILED")
    sys.exit(0 if wrote else 1)


if __name__ == "__main__":
    main()
