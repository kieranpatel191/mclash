#!/usr/bin/env python3
"""Verify and stage Mclash Windows x64 cloud artifacts into AppOps release layout."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parent.parent
EXPECTED_ENGINE_TREE = "d79d0da43cafe5e80cad59340714d30a2a196e46"
EXPECTED_HELPER_SERVICE = "MclashHelperService"
EXPECTED_HELPER_PORT = 47895


def read_version_dash() -> str:
    for line in (ROOT / "pubspec.yaml").read_text(encoding="utf-8").splitlines():
        if line.startswith("version:"):
            return line.split(":", 1)[1].strip().replace("+", "-")
    raise RuntimeError("Could not parse version from pubspec.yaml")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(1024 * 1024):
            h.update(chunk)
    return h.hexdigest()


def locate_artifact_dir(custom_dir: str | None) -> Path:
    if custom_dir:
        base = Path(custom_dir).expanduser().resolve()
    else:
        base = ROOT / "dist" / "windows-x64"
    nested = base / "windows-x64"
    if (nested / "windows-x64-manifest.json").exists():
        return nested
    return base


def verify_artifacts(src_dir: Path, version: str) -> tuple[Path, Path, dict]:
    manifest_path = src_dir / "windows-x64-manifest.json"
    if not manifest_path.exists():
        raise FileNotFoundError(
            f"Missing {manifest_path}. Run `mdev build windows-x64` first."
        )
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("version") != version:
        raise ValueError(
            f"Manifest version mismatch: expected {version}, got {manifest.get('version')}"
        )
    if manifest.get("engineTree") != EXPECTED_ENGINE_TREE:
        raise ValueError(
            f"Engine tree mismatch: expected {EXPECTED_ENGINE_TREE}, got {manifest.get('engineTree')}"
        )
    if manifest.get("helperService") != EXPECTED_HELPER_SERVICE:
        raise ValueError(
            f"Helper service mismatch: expected {EXPECTED_HELPER_SERVICE}, got {manifest.get('helperService')}"
        )
    if int(manifest.get("helperPort", 0)) != EXPECTED_HELPER_PORT:
        raise ValueError(
            f"Helper port mismatch: expected {EXPECTED_HELPER_PORT}, got {manifest.get('helperPort')}"
        )

    setup_name = f"Mclash-{version}-windows-x64-setup.exe"
    portable_name = f"Mclash-{version}-windows-x64-portable.zip"
    setup_path = src_dir / setup_name
    portable_path = src_dir / portable_name
    for p in (setup_path, portable_path):
        if not p.exists():
            raise FileNotFoundError(f"Missing expected artifact: {p}")

    by_name = {item["file"]: item for item in manifest.get("artifacts", [])}
    for p in (setup_path, portable_path):
        actual_sha = sha256_file(p)
        expected_sha = by_name.get(p.name, {}).get("sha256", "").lower()
        if actual_sha != expected_sha:
            raise ValueError(
                f"SHA-256 mismatch for {p.name}: actual={actual_sha} != manifest={expected_sha}"
            )
    return setup_path, portable_path, manifest


def stage_into_appops(setup_path: Path, portable_path: Path, version: str) -> Path:
    out_dir = ROOT / "dist" / "windows-release"
    out_dir.mkdir(parents=True, exist_ok=True)
    for src in (setup_path, portable_path):
        shutil.copy2(src, out_dir / src.name)

    ledger = Path.home() / ".local/share/appops/ledger/mclash/stable" / f"{version}.json"
    if not ledger.exists():
        print(f"Staged verified artifacts into {out_dir} (no local AppOps ledger yet for {version}).")
        return out_dir

    record = json.loads(ledger.read_text(encoding="utf-8"))
    release_dir = Path(record["stagingDir"]) / "release"
    release_json_path = release_dir / "release.json"
    sums_path = release_dir / "SHA256SUMS.txt"
    if not release_json_path.exists():
        return out_dir

    for src in (setup_path, portable_path):
        shutil.copy2(src, release_dir / src.name)

    win_entries = [
        {
            "url": f"/downloads/stable/{version}/{setup_path.name}",
            "file": setup_path.name,
            "label": "下载 Windows 安装版",
            "platform": "Windows 10/11 · 64 位安装版 (x64)",
            "size": setup_path.stat().st_size,
            "sha256": sha256_file(setup_path),
        },
        {
            "url": f"/downloads/stable/{version}/{portable_path.name}",
            "file": portable_path.name,
            "label": "下载 Windows 免安装版",
            "platform": "Windows 10/11 · 便携压缩包 (x64 ZIP)",
            "size": portable_path.stat().st_size,
            "sha256": sha256_file(portable_path),
        },
    ]

    rel_data = json.loads(release_json_path.read_text(encoding="utf-8"))
    existing = [
        d for d in rel_data.get("downloads", [])
        if d.get("file") not in {setup_path.name, portable_path.name}
    ]
    rel_data["downloads"] = existing + win_entries
    win_artifact_entries = [
        {
            "file": e["file"],
            "label": e["label"],
            "platform": e["platform"],
            "size": e["size"],
            "sha256": e["sha256"],
        }
        for e in win_entries
    ]
    existing_artifacts = [
        a for a in rel_data.get("artifacts", [])
        if a.get("file") not in {setup_path.name, portable_path.name}
    ]
    rel_data["artifacts"] = existing_artifacts + win_artifact_entries
    release_json_path.write_text(
        json.dumps(rel_data, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    ledger_artifacts = [
        a for a in record.get("artifacts", [])
        if a.get("file") not in {setup_path.name, portable_path.name}
    ]
    record["artifacts"] = ledger_artifacts + win_artifact_entries
    ledger.write_text(
        json.dumps(record, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    sums_lines = [
        f"{d['sha256']}  {d['file']}" for d in rel_data["downloads"]
    ]
    sums_path.write_text("\n".join(sums_lines) + "\n", encoding="utf-8")
    print(f"Merged Windows x64 artifacts into AppOps release dir: {release_dir}")
    return release_dir


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify & stage Mclash Windows x64 release")
    parser.add_argument("action", choices=("verify", "stage"))
    parser.add_argument("--dir", help="Artifact directory (default: dist/windows-x64)")
    args = parser.parse_args()

    version = read_version_dash()
    src_dir = locate_artifact_dir(args.dir)
    setup_path, portable_path, manifest = verify_artifacts(src_dir, version)
    print(f"Verified Windows x64 build {version} (coreSha256={manifest['coreSha256'][:16]}...):")
    print(f"  - {setup_path.name} ({setup_path.stat().st_size / 1024 / 1024:.1f} MB)")
    print(f"  - {portable_path.name} ({portable_path.stat().st_size / 1024 / 1024:.1f} MB)")

    if args.action == "stage":
        stage_into_appops(setup_path, portable_path, version)
    return 0


if __name__ == "__main__":
    sys.exit(main())
