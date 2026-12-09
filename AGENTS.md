# AGENTS.md

This file provides guidance for AI coding agents working with code in this repository.

## Project Overview

FlClash is a multi-platform proxy client based on ClashMeta (mihomo), built with Flutter. Supports Android, Windows,
macOS, and Linux. Material You design with Surfboard-like UI.

## Mclash Customization Notes

This repository is currently maintained as a customized Mclash build. Keep the original FlClash core, Dashboard,
Proxies, Profiles, Tools, and mihomo protocol paths intact unless the user explicitly asks otherwise.

Primary customization surface:

- `lib/custom/beginner_home.dart` — Mclash beginner home, mode cards, node picker, recommendation UI, traffic modules.
- `lib/custom/ai_shield/` — 4-pillar AI Shield (`127.0.0.1:27890` no-UDP dedicated ingress, `Mclash-AI-Relay` two-hopresidential relay, Fail-Closed `REJECT` + `rcode://refused` kill-switch, 12-check purity audit, and host Seatbelt/telemetry guards).
- `lib/custom/smart_proxy/` — same-country smart selection, failover scoring, probe planning, and recommendation logic.
- `lib/models/config.dart` — `BeginnerHomeProps`, `BeginnerProxyTarget`, and `AiShieldConfig` config models.
- `lib/database/smart_proxy_probe_records.dart` — local-only probe history for smart proxy scoring (`idx_probe_created_at` indexed).
- `lib/custom/upgrade_self_heal.dart` — one-time build-upgrade self-heal (flushes stale Fake-IP `cache.db`, `<16B` corrupted `.mrs` files, and stuck kill-switch/TUN flags while preserving SQLite profiles).
- `tools/mclash-agent` — zero-dependency Python 3 stdlib CLI (`schema`, `status`, `install`, `bootstrap`, `config`, `doctor`, `fix-env`) bundled inside macOS app and repo for Claude Code, Codex, Antigravity, and Cursor agents.
- `tools/mclash_agent_config.dart` — dry-run-first local JSON/plist config CLI with schema & region/port validation for Codex or other agents.

Important product rules:

- The new home has three user-facing modes: `日常代理`, `深度代理`, and `自定义模式`.
- `自定义模式` must continue to enter the original Dashboard path.
- Do not show real IP on the beginner home.
- `manual` target means the user locked one node.
- `autoCountry` means same-country fallback; it should not silently replace the manual node during normal operation.
- Automatic cross-profile failover requires an explicit same-country entry in `failoverTargets`.
  Other countries can appear in the picker but are excluded from automatic recovery.
- Main-line recovery should notify only; do not auto-switch back unless the product decision changes.
- Global routing is separate from system-proxy/TUN takeover. Use the engine's existing `GLOBAL` selector;
  do not inject a duplicate group. Confirm the effective selection and mode, await the current profile's
  `selectedMap` persistence, and honor connection-reset preferences before reporting success.
- Switching from `日常代理` to `深度代理` (TUN) must be atomic (`SetupAction.setTunEnabledAtomically` + `withStatusTransaction`): keep active `systemProxy` enabled until TUN authorization and listener startup succeed (`realTunEnable == true`), then disable `systemProxy` and re-claim `SmartProxyPolicy.deep` ownership; on cancellation or failure, roll back to the active daily state without dropping connectivity.
- Enabling `AI 护航` promotes to `深度代理` (TUN) + `Mode.rule` by default (unless an external TUN conflict leads the user/startup shield to run in coexistence mode), locks strictly to a single exit (`allowSameCountryFailover: false` enforced by default; `[pinnedNode, 'REJECT']`), and `LaneScene.ai` is strictly Fail-Closed (`REJECT` + `rcode://refused` when `strictFailClosed` / `emergencyKillSwitch` is active; never `DIRECT`).
- On Windows, TUN defaults to `TunStack.gvisor` (`Config.realFromJson` & `TunExt.getRealTun` auto-promote legacy `mixed` -> `gvisor` to avoid WFP Winsock inbound drops on Public networks), with idempotent `FlClashCore.exe` inbound/outbound Windows Firewall rules registered by installer, UAC script, and `MclashHelperService`.
- Temporary files passed to the Go core (`appPath.tempDir` / `CoreController.validateConfig`) must reside under `<homeDirPath>/temp` so `os.Root` (`core/data_scope.go`) accepts them across macOS, Windows, and Linux.
- On macOS, TUN DNS uses `mihomo v1.19.34+` native `SCDynamicStore` (`tun.dns-mode: "native"`), never `networksetup -setdnsservers` mutations, and `CoreController.init` grants inherited APFS user ACLs on `homeDirPath` before starting a setuid-root helper.
- App branding is `Mclash`; the logo source is the morewater circle + blue wave mark. Keep app icons, in-app logo, and
  tray/status assets visually consistent.

Project documentation follows a **4-tier Progressive Disclosure (`L0 → L3`)** system under `docs/zh-CN/` (start with the hub):

- **L0 Hub & Handoff**:
  - `docs/zh-CN/README.md` — master progressive-disclosure index (start here).
  - `docs/zh-CN/LATEST-STATUS-HANDOFF.zh-CN.md` — current `0.9.26+2026120803` baseline, hashes, and verification status.
  - `docs/zh-CN/ROLLBACK-AND-RELEASES.zh-CN.md` — stage Git tags, artifact hashes, and 1-command rollback recipes.
- **L1 Canonical Specs (Single Source of Truth)**:
  - `docs/zh-CN/PRD.zh-CN.md` — canonical Product Requirements Document.
  - `docs/zh-CN/HLD.zh-CN.md` — canonical High-Level System & Concurrency Design.
  - `docs/zh-CN/ARCHITECTURE.zh-CN.md` — end-to-end source map and data-flow quick reference.
  - `PROJECT_PROGRESS_ROADMAP.zh-CN.md` — full lifecycle progress & prioritized next-version roadmap.
- **L2 Domain Guides & Runbooks**:
  - `core/ENGINE.md` — pinned `mihomo v1.19.34-mclash.1` tree, 3-patch series, and macOS privileged helper contract.
  - `docs/zh-CN/UPSTREAM-UPGRADE-STRATEGY.zh-CN.md` — decoupled upstream `FlClash / mihomo` upgrade SOP.
  - `docs/zh-CN/PROJECT-HANDOFF.zh-CN.md`, `docs/zh-CN/mclash-agent-control-guide.md`, `docs/zh-CN/dev-notes-lessons.zh-CN.md`.
- **L3 Milestone Evidence & Archive**:
  - `docs/zh-CN/upgrade-20261130-v092/README.md`, `docs/zh-CN/global-mode-20261002/README.md`, `docs/zh-CN/upgrade-20261001/README.md`, and `docs/zh-CN/archive/` (read-only historical drafts).

## Common Development Commands

### Building

```bash
# Preserve the Mclash engine patch; reconstruct fresh checkouts via core/ENGINE.md.
# Do not reset the core/Clash.Meta checkout to an upstream release implicitly.

# Full package build (Go core + Flutter + packaging) via setup.dart
dart setup.dart macos
dart setup.dart linux
dart setup.dart windows
dart setup.dart android

# Build only the Go core (skip Flutter packaging)
bash plugins/setup/buildkit/run_build_tool.sh macos
bash plugins/setup/buildkit/run_build_tool.sh linux
bash plugins/setup/buildkit/run_build_tool.sh windows
bash plugins/setup/buildkit/run_build_tool.sh android
```

### Flutter Development

```bash
# Latest verified macOS toolchain: Flutter 3.44.2 / Dart 3.12.2 / Go 1.27.4 / Rust 1.95.0.
# This checkout has no .fvmrc. Use FVM only if explicitly configured locally.

# Plain Flutter also works when your global SDK matches the project constraints
flutter pub get
flutter run        # Run on connected device/desktop
flutter test        # Run all tests (use flutter test, not dart test — models pull in Flutter types)
```

### Code Generation

Required after modifying models, providers, or database schema:

```bash
dart run build_runner build --delete-conflicting-outputs
dart run build_runner watch  # Continuous regeneration
```

Code generation covers: Riverpod providers (`riverpod_generator`), models (`freezed`, `json_serializable`), and database
tables (`drift_dev`).

### Testing

Tests use `package:test/test.dart` for pure Dart logic (common utils, models) and `flutter_test` for provider/widget tests.
`mocktail` is the mocking framework.

```bash
flutter test test/models/      # Model serialization & extension round-trip tests
flutter test test/core/        # CoreController tests (mocked CoreHandlerInterface)
flutter test test/providers/   # Riverpod provider tests (config & app state notifiers)
flutter test test/common/      # Utility function tests (utils, string, iterable, fixed, etc.)
flutter test test/database/    # Database type converter tests
flutter test test/widgets/     # Widget-level rendering/interaction tests
flutter test test/setup_test.dart
flutter test plugins/proxy/test/proxy_test.dart  # Dart tests for bundled plugin packages
```

Root `flutter test` only discovers the root package's `test/` directory by default. Include bundled plugin Dart tests by
passing their paths explicitly, or run `flutter test` from that plugin package directory. Native plugin tests under
platform folders (for example Windows C++ tests) are not run by `flutter test`.

**Mocking `CoreHandlerInterface`:** Use `CoreController.test(mock)` to inject a mock interface. Call
`CoreController.resetInstance()` in `tearDown` to clean up the singleton between tests. Remember to
`registerFallbackValue()` for freezed params used with `any()` matchers.

**Provider tests:** Use `ProviderContainer` directly (no widget tree needed for simple notifiers). The Riverpod
generated `update()` method takes a callback: `notifier.update((state) => newValue)`.

**Model round-trip tests:** Always go through `jsonEncode`/`jsonDecode` when testing freezed models with
nested objects — `toJson()` stores child objects directly (not as maps), so direct `fromJson(toJson())`
fails for nested freezed types.

### Build Dependencies

**Linux:** `sudo apt-get install libayatana-appindicator3-dev libkeybinder-3.0-dev`

**Windows:** GCC and Inno Setup. `ANDROID_NDK` env var for Android builds.

**macOS:** `npm install -g appdmg` for DMG creation.

## Architecture

### Core Integration (Go ClashMeta <-> Flutter)

This is the most important architectural concept. The Go proxy core (`core/`) operates in two modes:

- **Android (lib mode):** Go core compiled as C shared library (`libclash.so`) via `go build -buildmode=c-shared` with
  CGO. Dart `CoreLib` calls the service MethodChannel; the Android native service uses the JNI bridge to reach the Go core.

- **Desktop (core mode):** Go core runs as a separate process with `CGO_ENABLED=0`. Flutter communicates via
  length-prefixed JSON frames through Rust IPC (Unix domain sockets on macOS/Linux, named pipes on Windows).
  Dart-side: `lib/core/service.dart` (`CoreService` class).

On macOS, administrator authorization installs a signed, version-matched core in
`/Library/PrivilegedHelperTools/com.follow.mclash.core`; the signed app bundle is not modified.
The helper authenticates its signed Mclash parent before accepting privileged IPC.
Without a valid matching helper, non-privileged operation uses the bundled core.

`lib/core/controller.dart` (`CoreController`) selects the implementation based on platform. `lib/core/interface.dart`
defines the shared `CoreHandlerInterface`.

Go core key files: `core/hub.go` (handler functions), `core/action.go` (dispatch), `core/lib.go` (CGO exports),
`core/server.go` (socket server).

### State Management (Riverpod)

Provider files in `lib/providers/`:

- `app.dart` - Runtime/UI state (logs, traffic, delays, loading, navigation)
- `config.dart` - Persistent config providers (app settings, theme, VPN, proxy style)
- `state.dart` - Derived/computed providers (navigation, proxy, tray, color scheme)
- `action.dart` - Business logic notifiers (setup, backup, core lifecycle, proxy selection)
- `database.dart` - Drift database provider wrappers

`globalState` (`lib/state.dart`) is a singleton holding app lifecycle, timers, theme, and the start/stop state.
Providers are generated into `lib/providers/generated/`.

### Database (Drift/SQLite)

Type-safe SQLite via Drift in `lib/database/`. Current schema version is 3. Tables are `Profiles`, `Scripts`, `Rules`,
`ProfileRuleLinks` (`profile_rule_mapping`), `ProxyGroups`, `IconRecords` (`icon_records`), and
`SmartProxyProbeRecords` (`smart_proxy_probe_records`). Rule scenes distinguish global added rules, profile added rules,
profile custom rules, and disabled links. Uses fractional indexing for rule and proxy-group ordering.

Generated Drift output lives in `lib/database/generated/database.g.dart`. After schema changes, run code generation and
add/update focused database tests under `test/database/` when converter or migration behavior changes.

### Manager Stack (Widget Tree)

Managers are nested InheritedWidgets/StatefulWidgets in `lib/application.dart`:

```
AppEnvManager > StatusManager > ThemeManager
  > [Desktop: WindowManager > TrayManager > HotKeyManager > ProxyManager]
  > [Android: AndroidManager > TileManager]
  > AppStateManager > CoreManager > ConnectivityManager
  > [Android: VpnManager | Desktop: WindowHeaderContainer]
```

Each manager in `lib/manager/` handles a specific platform concern. Desktop-only managers are conditionally inserted.

### Core Controller + Actions

`lib/core/controller.dart` (`CoreController`) is a singleton facade over `CoreHandlerInterface`. All 25+ public methods
use the platform-specific interface (Android service or desktop IPC). Has `@visibleForTesting` constructor and
`resetInstance()` for test injection.

Business logic lives in Riverpod notifier classes in `lib/providers/action.dart`:

- `CommonAction` — update check, common UI operations
- `SetupAction` — config setup, TUN management
- `BackupAction` — backup/restore with WebDAV sync
- `CoreAction` — core lifecycle (init, connect, restart, shutdown)
- `SystemAction` — system integration (tray, exit, brightness)
- `StoreAction` — profile storage operations
- `ThemeAction` — theme state updates
- `ProxiesAction` — group management, proxy selection
- `ProfilesAction` — profile CRUD, auto-update, import

### Platform Managers (`lib/manager/`)

Desktop: `WindowManager`, `TrayManager`, `HotKeyManager`, `ProxyManager`
Mobile: `AndroidManager`, `TileManager`, `VpnManager`
Shared: `ConnectivityManager`, `CoreManager`, `AppStateManager`, `StatusManager`, `ThemeManager`

### Build System

`setup.dart` (project root) is the release build orchestrator:

1. On Windows, pre-builds Go core via `dart run build_tool windows` and reads `core_sha256.json`
2. Writes `env.json` (APP_ENV)
3. Passes SHA256 as `--dart-define=CORE_SHA256=$val` (compile-time embedded, secure; Windows only)
4. Activates `flutter_distributor` for packaging

Go core building is handled by `build_tool`, a standalone Dart CLI in `plugins/setup/buildkit/build_tool/`.
Platform build hooks inside `flutter build` trigger `build_tool` automatically:

- **macOS:** podspec script phase → `build_pod.sh` → `build_tool macos`
- **Linux:** CMake include → `buildkit/cmake/buildkit.cmake` → `build_tool linux`
- **Windows:** CMake include → `buildkit/cmake/buildkit.cmake` → `build_tool windows` (debug: `--dev` via `CMAKE_BUILD_TYPE`)
- **Android:** Gradle include → `buildkit/gradle/plugin.gradle` → `build_tool android`

**Windows helper auth (release):** Core SHA256 is embedded in both the Flutter app (`--dart-define`) and the Rust
helper (`TOKEN` env var during cargo build). The Dart app pings the helper and verifies the token matches.

**Windows helper auth (debug):** The Rust helper skips token verification when built in debug mode
(`cfg!(debug_assertions)`), so `flutter run` works without any SHA256 dance.

`plugins/setup/` is an FFI plugin that exists solely as a build harness — it carries no Dart API, only platform build hooks
(podspec, CMake, Gradle) that trigger Go compilation. Windows builds also compile a Rust helper (`services/helper/`) via
`RustBuilder`.

Build configuration defaults live in `build_tool/lib/src/options.dart` and can be overridden via `build_config.yaml`
in the project root.

Architecture detection is automatic (host arch via `uname -m` on Unix, `PROCESSOR_ARCHITECTURE` on Windows). The
`--description` flag passed to flutter_distributor adds arch suffix to artifact names (e.g.,
`FlClash-0.8.93-macos-arm64.dmg`).

### Local Plugins (`plugins/`)

- `setup` - Build harness FFI plugin (triggers Go/Rust compilation per platform)
- `proxy` - System proxy configuration
- `rust_api` - Flutter Rust Bridge FFI plugin (named pipe / local socket communication)
- `tray_manager` - System tray (forked/custom)
- `wifi_ssid` - Wi-Fi SSID detection
- `window_ext` - Window extensions
- `flutter_distributor` - App packaging/distribution

### Rust Helper Service (`services/helper/`)

Windows-only privileged helper for starting the core as admin and managing TUN. Built with
`cargo build --release --features windows-service`. Token-based auth with Flutter app.

### Localization

ARB files in `arb/`. Generated via `flutter_intl` into `lib/l10n/`. Use `AppLocalizations.of(context)!` for strings.

**Supported locales:** `en`, `zh_CN`, `ja`, `ru`

**Access patterns:**

- In widgets with BuildContext: `context.appLocalizations.key` (import `common.dart`)
- In controllers/providers/non-widget code: `currentAppLocalizations.key` (import `app_localizations.dart`)
