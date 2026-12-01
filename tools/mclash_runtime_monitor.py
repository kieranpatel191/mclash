"""Record a bounded stop/start check without relying on the online chat link."""
import argparse
import json
import re
import socket
import subprocess
import time

parser = argparse.ArgumentParser()
parser.add_argument('--seconds', type=float, default=20)
parser.add_argument('--port', type=int, default=7890)
args = parser.parse_args()
started = time.monotonic()
samples = []
clean_stop = False
restored = 0

while time.monotonic() - started < args.seconds:
    proxy = subprocess.check_output(['scutil', '--proxy'], text=True)
    flags = []
    for key in ['HTTPEnable', 'HTTPSEnable', 'SOCKSEnable']:
        match = re.search(key + r'\s*:\s*(\d+)', proxy)
        flags.append(int(match.group(1)) if match else 0)
    with socket.socket() as connection:
        connection.settimeout(.1)
        listening = connection.connect_ex(('127.0.0.1', args.port)) == 0
    route = subprocess.check_output(['/sbin/route', '-n', 'get', '1.1.1.1'], text=True)
    match = re.search(r'interface:\s*(\S+)', route)
    interface = match.group(1) if match else None
    off = not any(flags) and not listening and interface is not None and not interface.startswith('utun')
    clean_stop = clean_stop or off
    on = all(flags) and listening and interface is not None and not interface.startswith('utun')
    restored = restored + 1 if clean_stop and on else 0
    samples.append({'elapsed': round(time.monotonic() - started, 2),
                    'proxyFlags': flags, 'portListening': listening, 'interface': interface})
    if restored >= 3:
        break
    time.sleep(.1)

print(json.dumps({'observedCleanStop': clean_stop, 'restoredDaily': restored >= 3,
                  'samples': samples}, indent=2))
if not clean_stop or restored < 3:
    raise SystemExit(1)
