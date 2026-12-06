## v0.9.25 (Mclash · 2026-12-06)

- Replace intrusive startup update modal and permanent `autoCheckUpdate: false` mute trap with a Cursor/Linear-grade ambient top-right update micro-pill (`MorewaterAmbientUpdatePill` across Beginner Home, AI Shield, Windows/Linux `WindowHeader`, Sidebar `AppIcon`, and System Tray) featuring 1-line `headline` hover popovers, `silent`/`normal`/`critical` urgency tiers, `0.0%` steady-state GPU cost, and per-version dismissal (`update-state.json`)

- Upgrade `MclashRelease` & `Request` transport (`lib/models/mclash_release.dart`, `lib/common/request.dart`) with dual-origin high-availability fallback (`mclash.morewater.top` + GitHub Releases mirror), HTTP `If-None-Match` (`304 Not Modified`) caching, post-core 8s startup & 4h wake-resume scheduling, strict `download['file']` path-traversal blocking, and local-bucket staged rollout (`rollout: 0..100`)

- Add one-click macOS cryptographic in-place `.app.zip` hot-swap (`launchMacosHotSwapFromVerifiedZip` + `verifyMacosBundleAppleDeveloperSignature`) enforcing SHA-256 + Apple Developer ID OID & Team `42M7GZT4B7` verification and atomic POSIX rollback, pairing with `v0.9.24` `CDHash` helper auth for zero-DMG-drag, zero-password TUN recovery

## v0.9.24 (Mclash · 2026-12-06)

- Redesign AI Shield into the v7 Morewater Obsidian 3-layer progressive fluid cockpit (`ai_cockpit_tab.dart`, `ai_shield_view.dart`, `ai_defense_channels_tab.dart`) with real-time Bezier dual-stream photon conduit, orbital connection gauge, inline IPv4 masking (`108.241.*.*`), native `MorewaterRouteBar`, and tactile stadium capsule actions while keeping Beginner Home UI 100% untouched

- Fix false-positive permanent `emergencyKillSwitch` lockouts during uplink congestion or transient proxy timeouts (`ai_shield_audit.dart`, `ai_shield_provider.dart`) by keeping `supportedRegion: null` on 0/6 probe timeouts and requiring positive restricted-country evidence (`CN`/`HK`/`RU`/etc.) or verified local sandbox leak before engaging persistent auto-cutoff

- Eliminate proxy-bootstrap and domestic split-DNS deadlocks (`lib/common/task.dart`) by enriching `proxy-server-nameserver` with encrypted IP-literal `DoH (#h3=false) + DoT (:853)` diversity (immune to GFW port-53 UDP poisoning and zero hostname bootstrap), adding fast native UDP + IP-literal DoH to domestic `nameserver-policy`, and auto-upgrading `http://cp.cloudflare.com/generate_204` group/provider health checks to `https://`

- Harden `CoreAction.ensureRuntimeHealthy` against macOS App Nap wake jitter (`lib/providers/action.dart`) via 2-attempt TCP/TUN confirmation, `hasPendingSetup` deferral, and 6-hour failure backoff on expired background subscription auto-updates

- Add cryptographic Apple `CDHash` equivalence verification to `MacosCoreHelper.isReady()` (`lib/common/macos_core_helper.dart`) under strict Developer ID designated requirements so UI/Dart upgrades reuse `/Library/PrivilegedHelperTools/com.follow.mclash.core` in ~430ms with zero non-root cold-start drop or Touch ID re-prompt

## v0.9.23 (Mclash · 2026-12-06)

- Isolate Go IPC control RPCs from async telemetry bursts (`core/server.go`, `core/hub.go`, `core/dial_socket.go`) via bounded non-blocking `asyncEventCh` (`cap=256`), `80/sec` wake-storm rate limiting, `512 KB` `AF_UNIX` socket buffers, and non-destructive `0`-byte write-deadline handling so UI/GPU stalls never close the `utun` tunnel

- Move desktop Unix IPC sockets out of macOS `dirhelper`-swept `/var/folders/.../T/` into `0700` `~/Library/Caches/mclash/mc_<token>.sock`, verify socket inode readiness before every spawn, and retry macOS privileged helper once on fresh IPC listener for transient non-`exit(78)` startup hiccups

- Preserve `SetupAction.hasRunIntent` indestructibly across crash/wake recovery (`runPreservingIntent`), expand `CoreManager.onCrash` to 6 graduated attempts (~74s window), and add end-to-end `CoreAction.ensureRuntimeHealthy` watchdog across `resumed`, window focus/restore, connectivity transitions, and 45s background heartbeat (`isInit`, `utun`, and AI Shield `:27890`)

- Pause ambient continuous GPU shaders when unfocused/minimized (`ambientMotionActiveNotifier` + `TickerMode` on background tabs + deduplicated tray updates), cutting idle CPU from `~60%` down to `0.2%–1.1%` (tray) / `~14%` (unfocused window)

- Add rotating redacted JSONL black-box runtime diagnostics (`<homeDir>/logs/mclash-runtime.jsonl`, `512 KB` cap + `.1` rotation, startup hydration of last 150 entries)

## v0.9.2 (Mclash · 2026-11-30)

- Upgrade engine submodule to `mihomo v1.19.34-mclash.1` (`sing-tun v0.4.29`, Go 1.27 `tfo-go` fix, `CVE-2026-97031`, Snell v6, macOS `libproc` process lookup)

- Fix macOS Deep Proxy (TUN) DNS takeover via native `SCDynamicStore` (`tun.dns-mode: "native"`), replacing fragile `networksetup` mutations

- Grant inherited APFS user ACLs on macOS `homeDirPath` before core init so `root`-written `cache.db` and `.mrs` rule-sets remain user-writable

- Make Daily-to-Deep mode switching atomic with deferred `systemProxy` disable, full failure rollback, and re-entrant status/debounce gating

- Fix `172.2*` public IP bypass leak in `defaultBypassDomain` with automatic legacy config migration, and enable Drift SQLite `WAL` mode

- Harden Go external rule-set provider side-update error propagation, `Config.realFromJson` subtree isolation, and `mclash_agent_config` macOS `.plist` support

## v0.9.1 (Mclash · 2026-10-02)

- Fix `Mode.global` routing using built-in `GLOBAL` selector with verified selection persistence and real-core HTTP regression suite

- Launch official AppOps release pipeline and website (`mclash.morewater.top`)

## v0.9.0 (Mclash · 2026-10-01)

- Replace in-bundle `setuid` mutation with signed `/Library/PrivilegedHelperTools/com.follow.mclash.core` + XNU parent code-signature verification and `os.Root` delete scoping

- Introduce Mclash Morewater beginner home (`日常代理` / `深度代理` / `自定义模式`), same-country smart failover, and AI / Streaming / Direct scene lanes

## v0.8.93

- Support custom overwrite

- Support run on demand

- Optimize windows ipc

- Optimize windows arm64

- Optimize build

- Optimize some details

- Update core

## v0.8.92

- Add sqlite store

- Optimize android quick action

- Optimize backup and restore

- Optimize more details

## v0.8.91

- Fix windows some issues

- Optimize overwrite handle

- Optimize access control page

- Optimize some details

## v0.8.90

- Fix android tile service

- Support append system DNS

- Fix some issues

- Update changelog

## v0.8.89

- Fix some issues

- Optimize Windows service mode

- Update core

- Update changelog

## v0.8.88

- Add android separates the core process

- Support core status check and force restart

- Optimize proxies page and access page

- Update flutter and pub dependencies

- Update go version

- Optimize more details

- Update changelog

## v0.8.87

- Optimize desktop view

- Optimize logs, requests, connection pages

- Optimize windows tray auto hide

- Optimize some details

- Update core

- Update changelog

## v0.8.86

- Fix windows tun issues

- Optimize android get system dns

- Optimize more details

- Update changelog

## v0.8.85

- Support override script

- Support proxies search

- Support svg display

- Optimize config persistence

- Add some scenes auto close connections

- Update core

- Optimize more details

## v0.8.84

- Fix windows service verify issues

- Update changelog

## v0.8.83

- Add windows server mode start process verify

- Add linux deb dependencies

- Add backup recovery strategy select

- Support custom text scaling

- Optimize the display of different text scale

- Optimize windows setup experience

- Optimize startTun performance

- Optimize android tv experience

- Optimize default option

- Optimize computed text size

- Optimize hyperOS freeform window

- Add developer mode

- Update core

- Optimize more details

- Add issues template

- Update changelog

## v0.8.82

- Optimize android vpn performance

- Add custom primary color and color scheme

- Add linux nad windows arm release

- Optimize requests and logs page

- Fix map input page delete issues

- Update changelog

## v0.8.81

- Add rule override

- Update core

- Optimize more details

- Update changelog

## v0.8.80

- Optimize dashboard performance

- Fix some issues

- Fix unselected proxy group delay issues

- Fix asn url issues

- Update changelog

## v0.8.79

- Fix tab delay view issues

- Fix tray action issues

- Fix get profile redirect client ua issues

- Fix proxy card delay view issues

- Add Russian, Japanese adaptation

- Fix some issues

- Update changelog

## v0.8.78

- Fix list form input view issues

- Fix traffic view issues

- Update changelog

## v0.8.77

- Optimize performance

- Update core

- Optimize core stability

- Fix linux tun authority check error

- Fix some issues

- Fix scroll physics error

- Update changelog

## v0.8.75

- Add windows storage corruption detection

- Fix core crash caused by windows resource manager restart

- Optimize logs, requests, access to pages

- Fix macos bypass domain issues

- Update changelog

## v0.8.74

- Fix some issues

- Update changelog

## v0.8.73

- Update popup menu

- Add file editor

- Fix android service issues

- Optimize desktop background performance

- Optimize android main process performance

- Optimize delay test

- Optimize vpn protect

- Update changelog

## v0.8.72

- Update core

- Fix some issues

- Update changelog

## v0.8.71

- Remake dashboard

- Optimize theme

- Optimize more details

- Update flutter version

- Update changelog

## v0.8.70

- Support better window position memory

- Add windows arm64 and linux arm64 build script

- Optimize some details

## v0.8.69

- Remake desktop

- Optimize change proxy

- Optimize network check

- Fix fallback issues

- Optimize lots of details

- Update change.yaml

- Fix android tile issues

- Fix windows tray issues

- Support setting bypassDomain

- Update flutter version

- Fix android service issues

- Fix macos dock exit button issues

- Add route address setting

- Optimize provider view

- Update changelog

- Update CHANGELOG.md

## v0.8.67

- Add android shortcuts

- Fix init params issues

- Fix dynamic color issues

- Optimize navigator animate

- Optimize window init

- Optimize fab

- Optimize save

## v0.8.66

- Fix the collapse issues

- Add fontFamily options

## v0.8.65

- Update core version

- Update flutter version

- Optimize ip check

- Optimize url-test

## v0.8.64

- Update release message

- Init auto gen changelog

- Fix windows tray issues

- Fix urltest issues

- Add auto changelog

- Fix windows admin auto launch issues

- Add android vpn options

- Support proxies icon configuration

- Optimize android immersion display

- Fix some issues

- Optimize ip detection

- Support android vpn ipv6 inbound switch

- Support log export

- Optimize more details

- Fix android system dns issues

- Optimize dns default option

- Fix some issues

- Update readme

## v0.8.60

- Fix build error2

- Fix build error

- Support desktop hotkey

- Support android ipv6 inbound

- Support android system dns

- fix some bugs

## v0.8.59

- Fix delete profile error

## v0.8.58

- Fix submit error 2

- Fix submit error

- Optimize DNS strategy

- Fix the problem that the tray is not displayed in some cases

- Optimize tray

- Update core

- Fix some error

## v0.8.57

- Fix tun update issues

- Add DNS override
- Fixed some bugs
- Optimize more detail

- Add Hosts override

## v0.8.56

- fix android tip error
- fix windows auto launch error

## v0.8.55

- Fix windows tray issues

- Optimize windows logic

- Optimize app logic

- Support windows administrator auto launch

- Support android close vpn

## v0.8.53

- Change flutter version

- Support profiles sort

- Support windows country flags display

- Optimize proxies page and profiles page columns

## v0.8.52

- Update flutter version

- Update version

- Update timeout time

- Update access control page

- Fix bug

## v0.8.51

- Optimize provider page

- Optimize delay test

- Support local backup and recovery

- Fix android tile service issues

## v0.8.49

- Fix linux core build error

- Add proxy-only traffic statistics

- Update core

- Optimize more details

- Merge pull request #140 from txyyh/main

- 添加自建 F-Droid 仓库相关 workflow
- Rename readme fingerprint

- Rename workflow deploy repo name

- Add download guide to README

- Add push release files to fdroid-repo

## v0.8.48

- Optimize proxies page

- Fix ua issues

- Optimize more details

## v0.8.47

- Fix windows build error

## v0.8.46

- Update app icon

- Fix desktop backup error

- Optimize request ua

- Change android icon

- Optimize dashboard

## v0.8.44

- Remove request validate certificate

- Sync core

## v0.8.43

- Fix windows error

## v0.8.42

- Fix setup.dart error

- Fix android system proxy not effective

- Add macos arm64

## v0.8.41

- Optimize proxies page

- Support mouse drag scroll

- Adjust desktop ui

- Revert "Fix android vpn issues"

- This reverts commit 891977408e6938e2acd74e9b9adb959c48c79988.

## v0.8.40

- Fix android vpn issues

- Fix android vpn issues

- Rollback partial modification

## v0.8.39

- Fix the problem that ui can't be synchronized when android vpn is occupied by an external

- Override default socksPort,port

## v0.8.38

- Fix fab issues

## v0.8.37

- Update version

- Fix the problem that vpn cannot be started in some cases

- Fix the problem that geodata url does not take effect

## v0.8.36

- Update ua

- Fix change outbound mode without check ip issues

- Separate android ui and vpn

- Fix url validate issues 2

- Add android hidden from the recent task

- Add geoip file

- Support modify geoData URL

## v0.8.35

- Fix url validate issues

- Fix check ip performance problem

- Optimize resources page

## v0.8.34

- Add ua selector

- Support modify test url

- Optimize android proxy

- Fix the error that async proxy provider could not selected the proxy

## v0.8.33

- Fix android proxy error

- Fix submit error

- Add windows tun

- Optimize android proxy

- Optimize change profile

- Update application ua

- Optimize delay test

## v0.8.32

- Fix android repeated request notification issues

## v0.8.31

- Fix memory overflow issues

## v0.8.30

- Optimize proxies expansion panel 2

- Fix android scan qrcode error

## v0.8.29

- Optimize proxies expansion panel

- Fix text error

## v0.8.28

- Optimize proxy

- Optimize delayed sorting performance

- Add expansion panel proxies page

- Support to adjust the proxy card size

- Support to adjust proxies columns number

- Fix autoRun show issues

- Fix Android 10 issues

- Optimize ip show

## v0.8.26

- Add intranet IP display

- Add connections page

- Add search in connections, requests

- Add keyword search in connections, requests, logs

- Add basic viewing editing capabilities

- Optimize update profile

## v0.8.25

- Update version

- Fix the problem of excessive memory usage in traffic usage.

- Add lightBlue theme color

- Fix start unable to update profile issues

- Fix flashback caused by process

## v0.8.23

- Add build version

- Optimize quick start

- Update system default option

## v0.8.22

- Update build.yml

- Fix android vpn close issues

- Add requests page

- Fix checkUpdate dark mode style error

- Fix quickStart error open app

- Add memory proxies tab index

- Support hidden group

- Optimize logs

- Fix externalController hot load error

## v0.8.21

- Add tcp concurrent switch

- Add system proxy switch

- Add geodata loader switch

- Add external controller switch

- Add auto gc on trim memory

- Fix android notification error

## v0.8.20

- Fix ipv6 error

- Fix android udp direct error

- Add ipv6 switch

- Add access all selected button

- Remove android low version splash

## v0.8.19

- Update version

- Add allowBypass

- Fix Android only pick .text file issues

## v0.8.18

- Fix search issues

## v0.8.17

- Fix LoadBalance, Relay load error

- Fix build.yml4

- Fix build.yml3

- Fix build.yml2

- Fix build.yml

- Add search function at access control

- Fix the issues with the profile add button to cover the edit button

- Adapt LoadBalance and Relay

- Add arm

- Fix android notification icon error

## v0.8.16

- Add one-click update all profiles
- Add expire show

## v0.8.15

- Temp remove tun mode

- Remove macos in workflow

- Change go version

## v0.8.14

- Update Version

- Fix tun unable to open

## v0.8.13

- Optimize delay test2

- Optimize delay test

- Add check ip

- add check ip request

## v0.8.12

- Fix the problem that the download of remote resources failed after GeodataMode was turned on, which caused the
  application to flash back.

- Fix edit profile error

- Fix quickStart change proxy error

- Fix core version

## v0.8.10

- Fix core version

## v0.8.9

- Update file_picker

- Add resources page

- Optimize more detail

- Add access selected sorted

- Fix notification duplicate creation issue

- Fix AccessControl click issue

## v0.8.7

- Fix Workflow

- Fix Linux unable to open

- Update README.md 3

- Create LICENSE
- Update README.md 2

- Update README.md

- Optimize workFlow

## v0.8.6

- optimize checkUpdate

## v0.8.5

- Fix submit error

## v0.8.4

- add WebDAV

- add Auto check updates

- Optimize more details

- optimize delayTest

## v0.8.2

- upgrade flutter version

## v0.8.1

- Update kernel
- Add import profile via QR code image

## v0.8.0

- Add compatibility mode and adapt clash scheme.

## v0.7.14

- update Version

- Reconstruction application proxy logic

## v0.7.13

- Fix Tab destroy error

## v0.7.12

- Optimize repeat healthcheck

## v0.7.11

- Optimize Direct mode ui

## v0.7.10

- Optimize Healthcheck

- Remove proxies position animation, improve performance
- Add Telegram Link

- Update healthcheck policy

- New Check URLTest

- Fix the problem of invalid auto-selection

## v0.7.8

- New Async UpdateConfig

- add changeProfileDebounce

- Update Workflow

- Fix ChangeProfile block

- Fix Release Message Error

## v0.7.7

- Update Selector 2

## v0.7.6

- Update Version

- Fix Proxies Select Error

## v0.7.5

- Fix the problem that the proxy group is empty in global mode.

- Fix the problem that the proxy group is empty in global mode.

## v0.7.4

- Add ProxyProvider2

## v0.7.3

- Add ProxyProvider

- Update Version

- Update ProxyGroup Sort

- Fix Android quickStart VpnService some problems

## v0.7.1

- Update version

- Set Android notification low importance

- Fix the issue that VpnService can't be closed correctly in special cases

- Fix the problem that TileService is not destroyed correctly in some cases

- Adjust tab animation defaults

- Add Telegram in README_zh_CN.md

- Add Telegram

## v0.7.0

- update mobile_scanner

- Initial commit