"""Record the signed embedded core and exact source identities before app sealing."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
app = Path(sys.argv[1])
core = app / "Contents/MacOS/FlClashCore"
host_engine = app / "Contents/Helpers/ssafe-engine"


def git(path, *args):
    return subprocess.check_output(["git", "-C", str(path), *args], text=True).strip()


data = {
    "clientCommit": git(ROOT, "rev-parse", "HEAD"),
    "clientTrackedChanges": bool(git(ROOT, "diff", "HEAD", "--name-only")),
    "clientDirty": bool(git(ROOT, "status", "--porcelain")),
    "engineCommit": git(ROOT / "core/Clash.Meta", "rev-parse", "HEAD"),
    "engineTree": git(ROOT / "core/Clash.Meta", "rev-parse", "HEAD^{tree}"),
    "engineDirty": bool(git(ROOT / "core/Clash.Meta", "status", "--porcelain")),
    "coreArchs": subprocess.check_output(["/usr/bin/lipo", "-archs", str(core)], text=True).split(),
    "coreSha256": hashlib.sha256(core.read_bytes()).hexdigest(),
    "hostEngineArchs": subprocess.check_output(["/usr/bin/lipo", "-archs", str(host_engine)], text=True).split()
    if host_engine.exists()
    else [],
    "hostEngineSha256": hashlib.sha256(host_engine.read_bytes()).hexdigest()
    if host_engine.exists()
    else None,
    "goBuildInfo": subprocess.check_output(["go", "version", "-m", str(core)], text=True),
}
if data["engineDirty"]:
    raise RuntimeError("Engine changes must be committed before packaging")
if data["clientDirty"] and os.environ.get("MCLASH_ALLOW_DIRTY_CLIENT") != "1":
    raise RuntimeError(
        "Client repository has uncommitted/untracked changes; commit before release packaging (or set MCLASH_ALLOW_DIRTY_CLIENT=1 for local dev smoke)"
    )
(app / "Contents/Resources/mclash-build.json").write_text(json.dumps(data, indent=2) + "\n")
