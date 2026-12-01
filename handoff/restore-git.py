"""Run once on a freshly extracted project to restore Git identity for release builds."""
from pathlib import Path
import json
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MODULES = json.loads((ROOT / 'handoff/submodules.json').read_text())
# Restrict repository creation to this copy and avoid host-specific hooks and encodings.
ENV = {k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
ENV.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull, GIT_ATTR_NOSYSTEM='1')
def git(path, *args, data=None):
    result = subprocess.run(['git','-c','core.autocrlf=false','-c','core.hooksPath='+os.devnull,'-C',str(path),*args],
                            input=data, stdout=subprocess.PIPE, env=ENV, check=True)
    return result.stdout.decode().strip()

def initialize(path):
    git(path,'init','-q','--template=','-b','handoff')

def main():
    paths = [ROOT / relative for relative in MODULES]
    if any((p / '.git').exists() for p in [ROOT, *paths]):
        sys.exit('Use a fresh extraction. A Git repository already exists here.')
    for relative, record in MODULES.items():
        path = ROOT / relative
        initialize(path)
        git(path,'add','-f','--','.')
        if git(path,'write-tree') != record['tree']:
            sys.exit(f'{relative}: extracted file bytes, links or modes differ. Use a fresh extraction.')
        commit = git(path,'hash-object','-t','commit','-w','--stdin',data=record['commit'].encode())
        if commit != record['head']:
            sys.exit(f'{relative}: commit identity mismatch.')
        (path / '.git/shallow').write_text(commit+'\n')
        git(path,'update-ref','refs/heads/handoff',commit)
        print(relative, commit)
    initialize(ROOT)
    git(ROOT,'add','--all')
    git(ROOT,'-c','user.name=Mclash Handoff','-c','user.email=handoff@localhost','commit','--quiet','-m','Import Mclash 0.9.1+2026100202 handoff snapshot')
    git(ROOT,'submodule','absorbgitdirs')
    git(ROOT,'submodule','init')
    print('Client snapshot',git(ROOT,'rev-parse','HEAD'))
if __name__ == '__main__':
    main()
