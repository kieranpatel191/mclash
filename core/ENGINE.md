# Mclash Engine Lock

Client: `0.9.1+2026100202`. Engine display: `v1.19.34-mclash.1`.

- Official mihomo v1.19.34: `0455d0d28c4526937380505153e65a843d8612e8`.
- Applied engine commit: `4c3a99e03c0fb4eaa76998290aab8a07a826c349`.
- Engine tree: `d79d0da43cafe5e80cad59340714d30a2a196e46`.
- Patch series is included in `tools/engine-patches/` (`0001` FlClash IPC compatibility, `0002` `msftncsi` fake-ip filter fix, `0003` macOS `libproc` socket process lookup).
- Build toolchain: Go 1.25.6+ (verified on Go 1.27.4 darwin/arm64); desktop `CGO_ENABLED=0`, `with_gvisor`.
- Existing Dart `data/code` IPC is retained. Geo updates call the engine's
  standard path-resolving functions; arbitrary requested geo filenames are not used.
- macOS TUN uses `tun.dns-mode: native` (`sing-tun` `SCDynamicStore` dynamic resolver, automatically released by `configd` on core exit) instead of mutating persistent `networksetup` DNS settings, and applies inherited user ACLs on `~/Library/Application Support/com.follow.mclash` so root-created cache/provider files remain writable by non-root runs.

The applied commit currently exists locally, not in an upstream remote. To
reconstruct the engine in a fresh checkout, fetch the official v1.19.34 tag,
create a local branch at the official SHA above and apply the supplied patches
in `tools/engine-patches/` with `git am`. The resulting tree must equal the recorded engine tree even if
commit metadata produces a different SHA. Do not run a blanket submodule reset
over local engine work.

The 0.9.1 client bridge restores cached and app-owned selector choices on the
new proxy objects before publishing them. It preserves cache precedence and
explicit DIRECT selections without changing the pinned mihomo tree. Global
mode selection and persistence belong to the Flutter application layer, not
to a modified engine default or an injected GLOBAL group.

## macOS Privileged IPC

The app leaves its notarized bundle unchanged. First TUN authorization installs
the core at `/Library/PrivilegedHelperTools/com.follow.mclash.core`. The installer
uses a root-only staging directory, verifies the new `com.follow.mclash.core`
Developer ID signature and team before granting setuid, removes payload ACLs,
and atomically replaces the helper. The parent directory must be root-owned,
non-writable by group/others, and free of ACLs. Runtime checks also reject helper
ACLs/symlinks and require exact bytes matching the current bundled core. Legacy
`FlClashCore` signatures do not qualify for installation by this mechanism.

The helper is launched on demand by Mclash, not by a persistent launch daemon.
An updated app prompts for reauthorization if its bundled core no longer matches
the helper. The helper's presence alone never proves that TUN is running.

The root core accepts only a Unix peer whose kernel-reported PID is its parent.
XNU code-signing queries require the real process to have the Mclash identifier,
team `42M7GZT4B7`, valid hardened runtime and library validation, without ad-hoc,
debugged or get-task-allow flags. An unsigned non-root development core remains
usable. A root command-line launch from a terminal is intentionally rejected.

The privileged data directory is derived from the real UID account record, not
`HOME` or IPC input. Deletion is restricted to `profiles` and `scripts`, using
Go's directory-handle-rooted operations to prevent symlink traversal races.

Apple API sources:
[operations](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/sys/codesign.h),
[process identity blob](https://github.com/apple-oss-distributions/xnu/blob/main/bsd/kern/kern_proc.c),
[signing flags](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/cs_blobs.h).

## Verification

```sh
cd core
CGO_ENABLED=0 go test -tags with_gvisor ./...
CGO_ENABLED=0 go build -tags with_gvisor -o ../work/upgrade-20261001/FlClashCore .
cd ..
python3 tools/mclash_core_smoke.py work/upgrade-20261001/FlClashCore
```

The smoke uses a temporary home, local file provider and a non-setuid core.
It does not enable TUN, change system proxy or use personal subscriptions.
Privileged TUN and signed app lifecycle are separate installation gates.
