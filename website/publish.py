"""Build the project-owned download page and deploy through AppOps primitives."""
import argparse
import datetime
import hashlib
import html
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
from string import Template
import subprocess
import time
import uuid
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent
PROJECT = ROOT.parent
DOMAIN = "mclash.morewater.top"
VERSION = (ROOT / "VERSION").read_text().strip()
OUT = PROJECT / "dist" / "website"

VERIFIED_ROUTES = (
    "index.html",
    "guide.html",
    "architecture.html",
    "assets/site.css",
    "assets/site.js",
    "assets/hero.js",
    "assets/mclash-icon.png",
    "assets/media/kv-founder-daylight.jpg",
    "assets/media/kv-architect-twilight.jpg",
    "assets/media/kv-director-gallery.jpg",
    "assets/media/kv-nomad-lounge.jpg",
    "assets/media/ui-real-cockpit.jpg",
    "assets/media/ui-real-defense.jpg",
    "assets/media/ui-real-purity.jpg",
    "assets/media/ui-real-updater.jpg",
    "assets/media/showcase-cockpit.jpg",
    "assets/media/showcase-ai-shield.jpg",
    "assets/media/showcase-purity-telemetry.jpg",
    "assets/media/showcase-tun-updater.jpg",
    "assets/media/showcase-blueprint.jpg",
    "assets/media/mclash-intro.mp4",
    "assets/media/mclash-intro-poster.jpg",
    "vendor/three.module.min.js",
    "vendor/three.core.min.js",
    "vendor/lucide.min.js",
    "logo.png",
    "latest.json",
)


def appops_module():
    source = Path.home() / ".codex/skills/appops/scripts/appops.py"
    spec = importlib.util.spec_from_file_location("appops", source)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


SSH_MUX_ARGS = [
    "-o",
    "ControlMaster=auto",
    "-o",
    "ControlPath=/tmp/mclash-ssh-%C",
    "-o",
    "ControlPersist=90",
    "-o",
    "ConnectTimeout=20",
]


def install_multiplexed_ssh(appops) -> None:
    """Reuse one SSH master connection across rapid ssh/rsync steps and retry transient resets."""
    orig_run = appops.run

    def mux_run(args, **kwargs):
        patched = list(args)
        is_remote = False
        if patched and patched[0] == "ssh":
            patched = ["ssh", *SSH_MUX_ARGS, *patched[1:]]
            is_remote = True
        elif patched and patched[0] == "rsync":
            patched = ["rsync", "-e", "ssh " + " ".join(SSH_MUX_ARGS), *patched[1:]]
            is_remote = True
        elif patched and patched[0] == "scp":
            patched = ["scp", *SSH_MUX_ARGS, *patched[1:]]
            is_remote = True
        if not is_remote:
            return orig_run(patched, **kwargs)
        last_exc = None
        for attempt in range(1, 5):
            try:
                return orig_run(patched, **kwargs)
            except Exception as exc:
                last_exc = exc
                if attempt == 4:
                    raise
                time.sleep(3 * attempt)
        raise last_exc

    appops.run = mux_run


def _derive_default_headline(notes_text: str) -> str:
    lines = [ln.strip() for ln in notes_text.splitlines() if ln.strip()]
    if not lines:
        return f"Mclash v{VERSION.split('-', 1)[0]} 性能优化与稳定性升级"
    first = re.sub(r"^v?\d+\.\d+\.\d+(?:[-+]\d+)?\s*[：:\-—·]\s*", "", lines[0])
    first = re.sub(r"^\d+[\.、\)]\s*", "", first)
    first = re.sub(r"[。；;！!]+$", "", first).strip()
    return first[:52] + ("…" if len(first) > 52 else "")


def _load_release_control_meta(notes_text: str) -> dict:
    meta_path = ROOT / "release-meta.json"
    raw = {}
    if meta_path.exists():
        raw = json.loads(meta_path.read_text(encoding="utf-8"))
    headline = (raw.get("headline") or "").strip() or _derive_default_headline(notes_text)
    urgency = str(raw.get("urgency") or "normal").strip().lower()
    if urgency not in {"silent", "normal", "critical"}:
        urgency = "normal"
    rollout_raw = raw.get("rollout", 100)
    rollout = max(0, min(100, int(round(float(rollout_raw))))) if isinstance(rollout_raw, (int, float)) else 100
    min_safe = raw.get("minSafeVersion")
    result = {
        "headline": headline,
        "urgency": urgency,
        "rollout": rollout,
    }
    if isinstance(min_safe, str) and re.match(r"^\d+\.\d+\.\d+[-+]\d+$", min_safe.strip()):
        result["minSafeVersion"] = min_safe.strip()
    return result


def _apply_release_control_fields(data: dict) -> dict:
    notes_text = str(data.get("notes") or (ROOT / "release-notes.txt").read_text(encoding="utf-8").strip())
    ctrl = _load_release_control_meta(notes_text)
    data["headline"] = ctrl["headline"]
    data["urgency"] = ctrl["urgency"]
    data["rollout"] = ctrl["rollout"]
    if "minSafeVersion" in ctrl:
        data["minSafeVersion"] = ctrl["minSafeVersion"]
    else:
        data.pop("minSafeVersion", None)
    if "artifacts" not in data or len(data.get("artifacts", [])) < len(data.get("downloads", [])):
        data["artifacts"] = [
            {k: v for k, v in item.items() if k != "url"}
            for item in data.get("downloads", [])
        ]
    return data


def _sync_remote_release_manifest_if_needed(appops, config, project) -> None:
    """Ensure remote `/downloads/<channel>/<VERSION>/release.json` carries `release-meta.json`
    fields and normalized `artifacts` even when `appops release` ran without `--local-only`
    (before the local ledger exists) or during a standalone rollout-percentage update."""
    vps_release_dir = f"{config['vps']['releasesRoot']}/{project['slug']}/{project['channel']}/{VERSION}"
    remote_rel = subprocess.run(
        [
            "curl",
            "--noproxy",
            "*",
            "-fsS",
            "--max-time",
            "15",
            f"https://{DOMAIN}/downloads/{project['channel']}/{VERSION}/release.json",
        ],
        capture_output=True,
        text=True,
    )
    if remote_rel.returncode != 0 or not remote_rel.stdout.strip():
        return
    remote_data = json.loads(remote_rel.stdout)
    normalized = _apply_release_control_fields(json.loads(remote_rel.stdout))
    normalized_text = json.dumps(normalized, ensure_ascii=False, indent=2) + "\n"
    if remote_data != normalized or remote_rel.stdout != normalized_text:
        tmp_manifest = OUT.parent / f".release-manifest-{VERSION}.json"
        tmp_manifest.parent.mkdir(parents=True, exist_ok=True)
        tmp_manifest.write_text(normalized_text, encoding="utf-8")
        try:
            appops.run(["rsync", "-az", str(tmp_manifest), f"{config['vps']['host']}:{vps_release_dir}/release.json"])
        finally:
            tmp_manifest.unlink(missing_ok=True)


def ensure_vps_immutable_release(appops, config, project, job_id: str) -> None:
    """When home NAS is offline during travel and release ran with --local-only,
    promote the verified local staging release to VPS before switching the website."""
    ledger = Path.home() / ".local/share/appops/ledger/mclash/stable" / f"{VERSION}.json"
    if not ledger.exists():
        _sync_remote_release_manifest_if_needed(appops, config, project)
        return
    record = json.loads(ledger.read_text())
    local_release_dir = Path(record["stagingDir"]) / "release"
    if not (local_release_dir / "SHA256SUMS.txt").exists():
        _sync_remote_release_manifest_if_needed(appops, config, project)
        return
    local_rel_json_path = local_release_dir / "release.json"
    if local_rel_json_path.exists():
        rel_payload = _apply_release_control_fields(json.loads(local_rel_json_path.read_text(encoding="utf-8")))
        local_rel_json_path.write_text(
            json.dumps(rel_payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    local_sums = (local_release_dir / "SHA256SUMS.txt").read_text().strip()
    probe = subprocess.run(
        [
            "curl",
            "--noproxy",
            "*",
            "-fsS",
            "--max-time",
            "15",
            f"https://{DOMAIN}/downloads/{project['channel']}/{VERSION}/SHA256SUMS.txt",
        ],
        capture_output=True,
        text=True,
    )
    if probe.returncode == 0:
        remote_sums = probe.stdout.strip()
        vps_release_dir = f"{config['vps']['releasesRoot']}/{project['slug']}/{project['channel']}/{VERSION}"
        if remote_sums == local_sums:
            if local_rel_json_path.exists():
                remote_rel = subprocess.run(
                    [
                        "curl",
                        "-fsS",
                        "--max-time",
                        "15",
                        f"https://{DOMAIN}/downloads/{project['channel']}/{VERSION}/release.json",
                    ],
                    capture_output=True,
                    text=True,
                )
                if remote_rel.returncode != 0 or remote_rel.stdout != local_rel_json_path.read_text(encoding="utf-8"):
                    appops.run(["rsync", "-az", str(local_rel_json_path), f"{config['vps']['host']}:{vps_release_dir}/"])
            return
        remote_map = dict(
            (parts[1], parts[0])
            for line in remote_sums.splitlines()
            if len(parts := line.split()) == 2
        )
        local_map = dict(
            (parts[1], parts[0])
            for line in local_sums.splitlines()
            if len(parts := line.split()) == 2
        )
        # Strictly forbid mutating any already-published artifact hash; allow additive multi-OS promotion.
        for fname, rsha in remote_map.items():
            if local_map.get(fname) != rsha:
                raise ValueError(f"Immutable artifact hash changed for {fname}")
        vps_release_dir = f"{config['vps']['releasesRoot']}/{project['slug']}/{project['channel']}/{VERSION}"
        new_files = [
            str(local_release_dir / fname)
            for fname in local_map
            if fname not in remote_map
        ] + [
            str(local_release_dir / "release.json"),
            str(local_release_dir / "SHA256SUMS.txt"),
        ]
        appops.run(["rsync", "-az", *new_files, f"{config['vps']['host']}:{vps_release_dir}/"])
        appops.run(["ssh", config["vps"]["host"], f"cd '{vps_release_dir}' && sha256sum -c SHA256SUMS.txt"])
        return
    vps_release_dir = f"{config['vps']['releasesRoot']}/{project['slug']}/{project['channel']}/{VERSION}"
    basis_release = next(
        (
            r
            for r in appops.release_history(project["slug"])
            if r.get("mode") == "published" and r["version"] != VERSION
        ),
        None,
    )
    appops.sync_immutable_release(
        config["vps"]["host"],
        local_release_dir,
        vps_release_dir,
        job_id,
        basis_release,
    )


def _local_artifact_entry(flavor: str, label: str, platform: str) -> dict:
    name = f"Mclash-{VERSION}-macos-{flavor}.dmg"
    url = f"/downloads/stable/{VERSION}/{name}"
    artifact = PROJECT / "dist/macos-release" / name
    if artifact.exists():
        size = artifact.stat().st_size
        digest = hashlib.sha256(artifact.read_bytes()).hexdigest()
    else:
        size = 81_500_000
        digest = "0" * 64
    return {
        "url": url,
        "file": name,
        "label": label,
        "platform": platform,
        "size": size,
        "sha256": digest,
    }


def _local_macos_zip_entries() -> list[dict]:
    entries = []
    specs = [
        (
            f"Mclash-{VERSION}-macos-arm64.zip",
            "macOS Apple Silicon 原位热升级包",
            "macOS 13+ · Apple Silicon (M1–M4)",
        ),
        (
            f"Mclash-{VERSION}-macos-x64.zip",
            "macOS Intel 原位热升级包",
            "macOS 13+ · Intel (x86_64)",
        ),
    ]
    for name, label, platform in specs:
        candidate = PROJECT / "dist/macos-release" / name
        if candidate.exists():
            entries.append(
                {
                    "url": f"/downloads/stable/{VERSION}/{name}",
                    "file": name,
                    "label": label,
                    "platform": platform,
                    "size": candidate.stat().st_size,
                    "sha256": hashlib.sha256(candidate.read_bytes()).hexdigest(),
                }
            )
    return entries


def _local_windows_entries() -> list[dict]:
    entries = []
    specs = [
        (
            f"Mclash-{VERSION}-windows-x64-setup.exe",
            "下载 Windows 安装版",
            "Windows 10/11 · 64 位安装版 (x64)",
        ),
        (
            f"Mclash-{VERSION}-windows-x64-portable.zip",
            "下载 Windows 免安装版",
            "Windows 10/11 · 便携压缩包 (x64 ZIP)",
        ),
    ]
    for name, label, platform in specs:
        for folder in (PROJECT / "dist/windows-release", PROJECT / "dist/windows-x64"):
            candidate = folder / name
            if candidate.exists():
                entries.append(
                    {
                        "url": f"/downloads/stable/{VERSION}/{name}",
                        "file": name,
                        "label": label,
                        "platform": platform,
                        "size": candidate.stat().st_size,
                        "sha256": hashlib.sha256(candidate.read_bytes()).hexdigest(),
                    }
                )
                break
    return entries
def metadata(online):
    if online:
        raw = subprocess.check_output(
            [
                "curl",
                "--noproxy",
                "*",
                "-fsS",
                "--max-time",
                "30",
                f"https://{DOMAIN}/downloads/stable/{VERSION}/release.json",
            ]
        )
        data = json.loads(raw)
        if data["project"] != "mclash" or data["version"] != VERSION:
            raise ValueError("Published release identity mismatch")
        return data
    ledger = Path.home() / ".local/share/appops/ledger/mclash/stable" / f"{VERSION}.json"
    if ledger.exists():
        record = json.loads(ledger.read_text())
        release = Path(record["stagingDir"]) / "release" / "release.json"
        if record.get("mode") in {"published", "local-only"} and release.exists():
            data = json.loads(release.read_text())
            if data.get("project") == "mclash" and data.get("version") == VERSION:
                _apply_release_control_fields(data)
                data["_previewPublished"] = True
                return data
    downloads = [
        _local_artifact_entry("arm64", "下载 Apple Silicon 版", "macOS 13+ · Apple Silicon (M1–M4)"),
        _local_artifact_entry("x64", "下载 Intel 芯片版", "macOS 13+ · Intel (x86_64)"),
        *_local_macos_zip_entries(),
        *_local_windows_entries(),
    ]
    return _apply_release_control_fields(
        {
            "project": "mclash",
            "channel": "stable",
            "version": VERSION,
            "notes": (ROOT / "release-notes.txt").read_text().strip(),
            "releasedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
            "downloads": downloads,
            "artifacts": [
                {k: v for k, v in item.items() if k != "url"} for item in downloads
            ],
        }
    )


def compute_asset_rev() -> str:
    """Compute a short deterministic content hash across website CSS/JS/media for cache-busting."""
    digest = hashlib.sha256()
    for folder in ("assets", "vendor"):
        base = ROOT / folder
        for path in sorted(p for p in base.rglob("*") if p.is_file()):
            digest.update(str(path.relative_to(ROOT)).encode("utf-8"))
            digest.update(path.read_bytes())
    return digest.hexdigest()[:10]


def build(online=False):
    data = metadata(online)
    arm_name = f"Mclash-{VERSION}-macos-arm64.dmg"
    x64_name = f"Mclash-{VERSION}-macos-x64.dmg"
    win_setup_name = f"Mclash-{VERSION}-windows-x64-setup.exe"
    win_zip_name = f"Mclash-{VERSION}-windows-x64-portable.zip"
    arm_artifact = next(item for item in data["downloads"] if item["file"] == arm_name)
    x64_artifact = next((item for item in data["downloads"] if item["file"] == x64_name), arm_artifact)
    win_setup_artifact = next((item for item in data["downloads"] if item["file"] == win_setup_name), None)
    win_zip_artifact = next((item for item in data["downloads"] if item["file"] == win_zip_name), None)
    published = online or data.pop("_previewPublished", False)
    release_date = (
        datetime.datetime.fromisoformat(data["releasedAt"].replace("Z", "+00:00"))
        .astimezone(ZoneInfo("Asia/Shanghai"))
        .date()
        .isoformat()
    )
    asset_rev = compute_asset_rev()
    values = {
        "download": arm_artifact["url"],
        "size": f'{arm_artifact["size"] / 1024 / 1024:.1f}',
        "sha256": arm_artifact["sha256"],
        "download_x64": x64_artifact["url"],
        "size_x64": f'{x64_artifact["size"] / 1024 / 1024:.1f}',
        "sha256_x64": x64_artifact["sha256"],
        "download_win": win_setup_artifact["url"] if win_setup_artifact else "",
        "trust": "Developer ID 签名 · Apple 公证已通过" if published else "本地候选预览 · 尚未正式发布",
        "dateLabel": "发布于" if published else "预览生成于",
        "version": VERSION.replace("-", "+", 1),
        "date": release_date,
        "short_version": VERSION.split("-", 1)[0],
        "notes": data.get("notes", ""),
        "checksums": f"/downloads/stable/{VERSION}/SHA256SUMS.txt",
        "asset_rev": asset_rev,
    }
    escaped = {key: html.escape(value, quote=True) for key, value in values.items()}
    if win_setup_artifact:
        win_url_esc = html.escape(win_setup_artifact["url"], quote=True)
        win_size_esc = html.escape(f'{win_setup_artifact["size"] / 1024 / 1024:.1f}', quote=True)
        win_sha_esc = html.escape(win_setup_artifact["sha256"], quote=True)
        escaped["win_hero_button"] = (
            f'<a class="button button-outline download" href="{win_url_esc}" '
            f'data-download="win-x64" download><i data-lucide="monitor"></i>Windows 版<span>Win 10/11 x64</span></a>'
        )
        escaped["win_download_button"] = (
            f'<a class="button button-dark-outline download" href="{win_url_esc}" '
            f'data-download="win-x64" download><i data-lucide="monitor"></i>Windows 64 位版<span>Win 10/11 · {win_size_esc} MB</span></a>'
        )
        escaped["win_guide_button"] = (
            f'<a class="button button-outline download" href="{win_url_esc}" '
            f'data-download="win-x64" download><i data-lucide="monitor"></i>Windows 64 位版<span>{win_size_esc} MB</span></a>'
        )
        zip_item = ""
        if win_zip_artifact:
            zip_sha_esc = html.escape(win_zip_artifact["sha256"], quote=True)
            zip_url_esc = html.escape(win_zip_artifact["url"], quote=True)
            zip_item = (
                f'<div class="checksum-item"><small><a href="{zip_url_esc}" download>Windows 便携版 (ZIP)</a></small>'
                f'<code class="hash-value-win-zip">{zip_sha_esc}</code>'
                f'<button class="icon-button copy-hash" data-hash="{zip_sha_esc}" aria-label="复制 Windows 便携版 SHA-256" title="复制 SHA-256"><i data-lucide="copy"></i></button></div>'
            )
        escaped["win_checksum_items"] = (
            f'<div class="checksum-item"><small>Windows 安装版 (x64)</small>'
            f'<code class="hash-value-win">{win_sha_esc}</code>'
            f'<button class="icon-button copy-hash" data-hash="{win_sha_esc}" aria-label="复制 Windows 安装版 SHA-256" title="复制 SHA-256"><i data-lucide="copy"></i></button></div>'
            + zip_item
        )
    else:
        escaped["win_hero_button"] = ""
        escaped["win_download_button"] = ""
        escaped["win_guide_button"] = ""
        escaped["win_checksum_items"] = ""
    if "artifacts" not in data or len(data.get("artifacts", [])) < len(data.get("downloads", [])):
        data["artifacts"] = [
            {k: v for k, v in item.items() if k != "url"}
            for item in data.get("downloads", [])
        ]
    for part in ("header", "footer"):
        escaped[part] = Template((ROOT / f"{part}.template.html").read_text()).substitute(escaped)
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True, exist_ok=True)
    for page in ("index", "guide", "architecture"):
        rendered = Template((ROOT / f"{page}.template.html").read_text()).substitute(escaped)
        (OUT / f"{page}.html").write_text(rendered)
    (OUT / "latest.json").write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    shutil.copy2(PROJECT / "exported-assets/mclash-logo.png", OUT / "logo.png")
    for directory in ("assets", "vendor"):
        shutil.copytree(ROOT / directory, OUT / directory)
    return data


def verify():
    for name in VERIFIED_ROUTES:
        route = "/" if name == "index.html" else "/" + name
        timeout_sec = "120" if name.endswith(".mp4") else "30"
        public = subprocess.check_output(["curl", "--noproxy", "*", "-fsS", "--max-time", timeout_sec, f"https://{DOMAIN}{route}"])
        if public != (OUT / name).read_bytes():
            raise ValueError(f"Published content mismatch: {route}")
        print(f"Verified content: {route}")
    release = metadata(online=True)
    public_latest = json.loads((OUT / "latest.json").read_text())
    if release != public_latest:
        raise ValueError("Website manifest does not match immutable release")
    checksums = subprocess.check_output(
        [
            "curl",
            "--noproxy",
            "*",
            "-fsS",
            "--max-time",
            "30",
            f"https://{DOMAIN}/downloads/stable/{VERSION}/SHA256SUMS.txt",
        ]
    ).decode()
    for item in release["downloads"]:
        expected_name = item["file"]
        if not any(line.split() == [item["sha256"], expected_name] for line in checksums.splitlines()):
            raise ValueError(f"Published checksum mismatch for {expected_name}")
        subprocess.run(
            [
                "curl",
                "--noproxy",
                "*",
                "-fsSI",
                "--max-time",
                "30",
                f"https://{DOMAIN}/downloads/stable/{VERSION}/{expected_name}",
            ],
            check=True,
        )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("version", "preview", "publish", "verify"))
    args = parser.parse_args()
    if args.action == "version":
        print(VERSION)
    elif args.action == "preview":
        build()
        print(OUT)
    elif args.action == "verify":
        verify()
    else:
        appops = appops_module()
        install_multiplexed_ssh(appops)
        config, project = appops.load_config(), appops.load_project("mclash")
        job = "mclash-web-" + datetime.datetime.now().strftime("%Y%m%d-%H%M%S") + "-" + uuid.uuid4().hex[:8]
        ensure_vps_immutable_release(appops, config, project, job)
        build(online=True)
        previous = appops.switch_site(config, project, OUT, job)
        try:
            verify()
        except Exception:
            appops.rollback_site(config, project, previous)
            raise
        print(f"https://{DOMAIN}/")


if __name__ == "__main__":
    main()
