#!/usr/bin/env python3
"""Verify global routing through real IPC and local-only HTTP traffic."""
import argparse
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import threading

import time
from mclash_core_smoke import call


class _QuietThreadingHTTPServer(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        _, exc, _ = sys.exc_info()
        if isinstance(exc, (BrokenPipeError, ConnectionResetError)):
            return
        super().handle_error(request, client_address)


def endpoint(marker):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = 'HTTP/1.1'
        def do_CONNECT(self):
            self.send_response(200)
            self.end_headers()
            self.wfile.flush()
            self.close_connection = False
            self.handle_one_request()

        def do_GET(self):
            body = marker.encode()
            self.send_response(200)
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    server = _QuietThreadingHTTPServer(('127.0.0.1', 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('core', type=Path)
    parser.add_argument('--select-global', action='store_true',
                        help='Select the existing GLOBAL target before changing mode')
    parser.add_argument('--stdio', action='store_true',
                        help='Expose the isolated core to the Flutter integration test')
    parser.add_argument('--provider-only', action='store_true',
                        help='Load proxy nodes from a local file provider')
    args = parser.parse_args()
    core = args.core.resolve()
    if os.geteuid() == 0 or core.stat().st_mode & 0o6000:
        raise RuntimeError('Use a non-setuid core and a non-root user')
    direct, proxy = endpoint('DIRECT'), endpoint('PROXY')
    try:
        with tempfile.TemporaryDirectory(prefix='mclash-global-') as temporary:
            root = Path(temporary)
            home = root / 'home'
            home.mkdir()
            with socket.socket() as reservation:
                reservation.bind(('127.0.0.1', 0))
                mixed_port = reservation.getsockname()[1]
            config = {
                'mixed-port': mixed_port, 'bind-address': '127.0.0.1',
                'allow-lan': False, 'mode': 'rule', 'ipv6': False,
                'dns': {'enable': False}, 'tun': {'enable': False},
                'geo-auto-update': False, 'external-controller': '',
                'profile': {'store-selected': False},
                'find-process-mode': 'off',
                'proxies': [{'name': 'Fixture Node', 'type': 'http',
                             'server': '127.0.0.1', 'port': proxy.server_port}],
                'proxy-groups': [{'name': 'Main', 'type': 'select',
                                  'proxies': ['Fixture Node', 'DIRECT']}],
                'rules': ['DOMAIN,localhost,DIRECT', 'MATCH,Main'],
            }
            if args.provider_only:
                (home / 'provider.yaml').write_text(json.dumps({'proxies': config.pop('proxies')}))
                config['proxy-providers'] = {'fixture': {
                    'type': 'file', 'path': 'provider.yaml',
                    'health-check': {'enable': False},
                }}
                config['proxy-groups'][0]['proxies'] = ['DIRECT']
                config['proxy-groups'][0]['use'] = ['fixture']
            (home / 'config.yaml').write_text(json.dumps(config))
            (home / 'profiles').mkdir()
            (home / 'profiles' / '1.yaml').write_text(json.dumps(config))
            with socket.socket(socket.AF_UNIX) as server:
                address = str(root / 'ipc.sock')
                server.bind(address)
                server.listen(1)
                server.settimeout(20)
                process = subprocess.Popen([str(core), address], cwd=home,
                                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                held = None
                try:
                    with server.accept()[0] as conn:
                        conn.settimeout(20)
                        assert call(conn, 'initClash', json.dumps({'home-dir': str(home), 'version': 1}))
                        assert call(conn, 'setupConfig', json.dumps({'selected-map': {'Main': 'Fixture Node'}})) == ''
                        assert call(conn, 'startListener')

                        def request(rule_direct=False):
                            host = 'localhost' if rule_direct else '127.0.0.1'
                            last_status = None
                            for attempt in range(3):
                                client = http.client.HTTPConnection('127.0.0.1', mixed_port, timeout=15)
                                try:
                                    client.request('GET', f'http://{host}:{direct.server_port}/route')
                                    response = client.getresponse()
                                    last_status = response.status
                                    if response.status == 200:
                                        return response.read().decode()
                                except (ConnectionError, http.client.HTTPException):
                                    if attempt == 2:
                                        raise
                                finally:
                                    client.close()
                                time.sleep(0.1 * (attempt + 1))
                            raise AssertionError(f'Unexpected HTTP status: {last_status}')

                        assert request() == 'PROXY', 'Rule baseline must use the configured proxy'
                        if args.stdio:
                            print(json.dumps({'ready': True, 'home': str(home), 'mixed-port': mixed_port}), flush=True)
                            for line in sys.stdin:
                                command = json.loads(line)
                                method = command['method']
                                try:
                                    if method in ('requestRoute', 'requestRuleDirectRoute'):
                                        data = request(rule_direct=method == 'requestRuleDirectRoute')
                                    elif method == 'openRuleDirectTunnel':
                                        if held is not None:
                                            held.close()
                                        held = http.client.HTTPConnection('127.0.0.1', mixed_port, timeout=5)
                                        held.set_tunnel('localhost', direct.server_port)
                                        held.request('GET', '/held')
                                        data = held.getresponse().read().decode()
                                    elif method == 'heldTunnelState':
                                        held.sock.settimeout(0.5)
                                        try:
                                            data = 'CLOSED' if held.sock.recv(1, socket.MSG_PEEK) == b'' else 'OPEN'
                                        except socket.timeout:
                                            data = 'OPEN'
                                    else:
                                        data = call(conn, method, command.get('data'))
                                    print(json.dumps({'data': data}), flush=True)
                                except Exception as error:
                                    print(json.dumps({'error': str(error)}), flush=True)
                                if method == 'shutdown':
                                    break
                            return
                        before = call(conn, 'getProxies')['proxies']['GLOBAL']['now']
                        if args.select_global:
                            assert call(conn, 'changeProxy', json.dumps({'group-name': 'GLOBAL', 'proxy-name': 'Main'})) == ''
                        assert call(conn, 'updateConfig', json.dumps({'mode': 'global'})) == ''
                        after = call(conn, 'getProxies')['proxies']['GLOBAL']['now']
                        actual = request()
                        result = {'rule_route': 'PROXY', 'global_before': before,
                                  'global_after': after, 'global_route': actual,
                                  'global_explicitly_selected': args.select_global,
                                  'tun_used': False, 'system_proxy_changed': False}
                        print(json.dumps(result), flush=True)
                        assert actual == 'PROXY', 'Global mode silently routed the request DIRECT'
                        assert call(conn, 'shutdown')
                finally:
                    if held is not None:
                        held.close()
                    if process.poll() is None:
                        process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait(timeout=5)
    finally:
        direct.shutdown()
        direct.server_close()
        proxy.shutdown()
        proxy.server_close()


if __name__ == '__main__':
    main()
