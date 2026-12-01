"""Verify the installed privileged core rejects an unsigned launching client."""
import json
from pathlib import Path
import socket
import stat
import subprocess
import tempfile

helper = Path('/Library/PrivilegedHelperTools/com.follow.mclash.core')
metadata = helper.stat()
if metadata.st_uid != 0 or not metadata.st_mode & stat.S_ISUID:
    raise RuntimeError('The installed helper is not root-owned setuid')

with tempfile.TemporaryDirectory(prefix='mclash-peer-') as temporary:
    address = str(Path(temporary) / 'peer.sock')
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        server.bind(address)
        server.listen(1)
        server.settimeout(5)
        process = subprocess.Popen([str(helper), address], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            connection, _ = server.accept()
            with connection:
                connection.settimeout(5)
                if connection.recv(1) != b'':
                    raise RuntimeError('Untrusted client was not rejected before IPC')
            output, error = process.communicate(timeout=5)
            rejected = b'client authorization failed' in output + error
            if not rejected:
                raise RuntimeError('No positive evidence of privileged peer rejection')
            print(json.dumps({'rootOwnedSetuid': True, 'unsignedParentRejected': True,
                              'exitCode': process.returncode, 'rpcCommandsSent': 0}))
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=3)
