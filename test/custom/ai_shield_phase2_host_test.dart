import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _HostTestProfiles extends Profiles {
  @override
  List<Profile> build() => const [
    Profile(
      id: 1,
      label: 'Primary',
      autoUpdateDuration: Duration(days: 1),
      currentGroupName: 'PROXY',
      selectedMap: {'PROXY': 'US-Clean-01'},
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engineBin = '${Directory.current.path}/libclash/macos/ssafe-engine';
  final hasEngine = Platform.isMacOS && File(engineBin).existsSync();

  group('Phase 2 MacosHostProtectionBridge & Real ssafe-engine Integration', () {
    test(
      'executes status, SHA-256 telemetry apply/restore, legacy backup import, and port-gated restart in isolated sandbox',
      () async {
        final sandbox = await Directory.systemTemp.createTemp('mclash-host-it-');
        try {
          final fakeHome = Directory('${sandbox.path}/home')..createSync();
          final supportRoot = Directory('${sandbox.path}/mclash-host')..createSync();
          final legacyRoot = Directory('${sandbox.path}/legacy-guard')..createSync();

          final claudeDir = Directory('${fakeHome.path}/.claude')..createSync();
          final codexDir = Directory('${fakeHome.path}/.codex')..createSync();
          final cursorDir = Directory(
            '${fakeHome.path}/Library/Application Support/Cursor/User',
          )..createSync(recursive: true);

          const origClaude = '{\n  "theme": "dark"\n}\n';
          const origCodex = 'model = "gpt-5"\n';
          const origCursor = '{\n  "editor.fontSize": 14\n}\n';
          const origZshrc = 'export EDITOR=vim\n';

          await File('${claudeDir.path}/settings.json').writeAsString(origClaude);
          await File('${codexDir.path}/config.toml').writeAsString(origCodex);
          await File('${cursorDir.path}/settings.json').writeAsString(origCursor);
          await File('${fakeHome.path}/.zshrc').writeAsString(origZshrc);

          final bridge = MacosHostProtectionBridge(
            executablePathOverride: engineBin,
            homeRootOverride: fakeHome.path,
            supportRootOverride: supportRoot.path,
            legacyRootOverride: legacyRoot.path,
          );
          expect(bridge.isSidecarAvailable, isTrue);

          final container = ProviderContainer(
            overrides: [
              aiHostProtectionBridgeProvider.overrideWithValue(bridge),
            ],
          );
          addTearDown(container.dispose);

          final ctrl = container.read(aiShieldControllerProvider);

          // 1) Initial status detects 3 installed clients in sandbox
          final initial = await ctrl.refreshHostStatus();
          expect(initial, isNotNull);
          expect(initial!.installedCount, 3);
          expect(initial.hasBackupManifest, isFalse);

          // 2) Apply SHA-256 backed telemetry shield
          final applied = await ctrl.applyHostTelemetryShield();
          expect(applied.ok, isTrue);
          expect(applied.verifiedSha256Count, greaterThanOrEqualTo(4));
          expect(
            await File('${claudeDir.path}/settings.json').readAsString(),
            contains('DISABLE_TELEMETRY'),
          );
          expect(
            await File('${cursorDir.path}/settings.json').readAsString(),
            contains('telemetry'),
          );

          final afterApply = container.read(aiShieldRuntimeProvider).hostSnapshot;
          expect(afterApply, isNotNull);
          expect(afterApply!.hasBackupManifest, isTrue);
          expect(afterApply.protectedCount, greaterThanOrEqualTo(3));

          // 3) Byte-exact restore verified by SHA-256
          final restored = await ctrl.restoreHostTelemetryBaseline();
          expect(restored.ok, isTrue);
          expect(
            await File('${claudeDir.path}/settings.json').readAsString(),
            origClaude,
          );
          expect(
            await File('${codexDir.path}/config.toml').readAsString(),
            origCodex,
          );
          expect(
            await File('${cursorDir.path}/settings.json').readAsString(),
            origCursor,
          );
          expect(await File('${fakeHome.path}/.zshrc').readAsString(), origZshrc);

          // 4) Legacy backup manifest non-destructive import
          final legacyBackups = Directory('${legacyRoot.path}/backups')
            ..createSync(recursive: true);
          final legacyClaudeBackup = File('${legacyBackups.path}/claude-orig.json');
          await legacyClaudeBackup.writeAsString(origClaude);
          await File(
            '${legacyBackups.path}/telemetry-baseline-manifest.json',
          ).writeAsString(
            jsonEncode({
              'createdAt': '2026-11-29T12:00:00Z',
              'entries': [
                {
                  'key': 'claude-settings',
                  'originalPath': '${claudeDir.path}/settings.json',
                  'existedBefore': true,
                  'backupPath': legacyClaudeBackup.path,
                },
              ],
            }),
          );

          final imported = await ctrl.importLegacyHostBackups();
          expect(imported.ok, isTrue);
          expect(legacyClaudeBackup.existsSync(), isTrue); // Original untouched!
          expect(
            container.read(aiShieldRuntimeProvider).hostSnapshot?.hasBackupManifest,
            isTrue,
          );

          // 5) Sandbox sync/audit & shell clobber safe fix
          await File('${fakeHome.path}/.zshrc').writeAsString(
            'export HTTP_PROXY="http://127.0.0.1:7890"\n',
          );
          final clobberFixed = await ctrl.fixHostShellClobber();
          expect(clobberFixed.ok, isTrue);
          expect(
            await File('${fakeHome.path}/.zshrc').readAsString(),
            contains(r'${HTTP_PROXY:-http://127.0.0.1:7890}'),
          );

          final sbSynced = await ctrl.syncHostSandbox(
            enable: true,
            allowLocalhostDev: true,
          );
          expect(sbSynced.ok, isTrue);
          expect(
            container.read(aiShieldRuntimeProvider).sandboxAudit?.passCount,
            4,
          );

          // 6) Closed dedicated port strictly refuses restart
          final closedRestart = await bridge.restartAgent(
            agentId: 'claudeDesktop',
            requirePort: 59996,
            dryRun: true,
          );
          expect(closedRestart.ok, isFalse);
        } finally {
          if (sandbox.existsSync()) {
            await sandbox.delete(recursive: true);
          }
        }
      },
      skip: !hasEngine ? 'ssafe-engine binary not staged on this host' : false,
    );

    testWidgets(
      'AiShieldView renders Phase 2 interactive host console, cautious Antigravity restart label, and zero SSAFE text',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1100, 1700));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const mockSnap = AiHostProtectionSnapshot(
          dedicatedPort: 27890,
          dedicatedPortOpen: true,
          desktopTakeoverActive: true,
          desktopDaemonPid: 4242,
          hasBackupManifest: true,
          backupEntryCount: 3,
          legacyBackupDetected: false,
          legacyBackupImported: true,
          shellBlockInstalled: true,
          installedCount: 2,
          runningCount: 2,
          protectedCount: 2,
          pendingRestartCount: 0,
          overallScore: 98,
          headline: '本机已安装客户端均已处于防漏静默保护态',
          protectedApps: [
            AiProtectedAppStatus(
              id: 'claudeDesktop',
              displayName: 'Claude 桌面端',
              categoryLabel: '桌面应用',
              installed: true,
              running: true,
              pidCount: 4,
              canLaunchGui: true,
              isActiveCurrentIde: false,
              severity: 'ok',
              statusSummary: '已锁定 AI 专口运行',
              sockets: AiHostSocketSummary(
                dedicated: 4,
                local: 1,
                total: 5,
                protectedPercent: 100,
              ),
            ),
            AiProtectedAppStatus(
              id: 'antigravity',
              displayName: 'Antigravity 桌面端',
              categoryLabel: 'AI IDE',
              installed: true,
              running: true,
              pidCount: 8,
              canLaunchGui: true,
              isActiveCurrentIde: true,
              severity: 'ok',
              statusSummary: '已锁定 AI 专口运行',
              sockets: AiHostSocketSummary(
                dedicated: 6,
                local: 2,
                total: 8,
                protectedPercent: 100,
              ),
            ),
          ],
          agents: [
            AiHostAgentStatus(
              id: 'claudeCode',
              displayName: 'Claude Code',
              shortName: 'Claude',
              subtitle: '~/.claude/settings.json',
              installed: true,
              running: true,
              pidCount: 1,
              proxyEnvProtected: true,
              telemetryProtected: true,
              needsRestartToApply: false,
              canAutomateLocal: true,
              canAutomateProxy: false,
              canSafeRelaunch: true,
              relaunchTargetId: 'claudeDesktop',
              isActiveCurrentIde: false,
              statusLabel: '运行中 · 已静默保护',
              detail: '本地配置与环境变量均已就绪。',
            ),
            AiHostAgentStatus(
              id: 'antigravity',
              displayName: 'Antigravity',
              shortName: 'Antigravity',
              subtitle: '专口精确阻断遥测域',
              installed: true,
              running: true,
              pidCount: 2,
              proxyEnvProtected: true,
              telemetryProtected: true,
              needsRestartToApply: false,
              canAutomateLocal: false,
              canAutomateProxy: true,
              canSafeRelaunch: true,
              relaunchTargetId: 'antigravity',
              isActiveCurrentIde: true,
              statusLabel: '运行中 · 已静默保护',
              detail: '内核专口已精确拦截上报域名，对话流零干扰。',
            ),
          ],
        );

        final fakeBridge = MacosHostProtectionBridge(
          executablePathOverride: engineBin,
          runner: (_, _) async => ProcessResult(0, 0, '', ''),
        );

        final container = ProviderContainer(
          overrides: [
            isStartProvider.overrideWith((_) => true),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_HostTestProfiles.new),
            aiHostProtectionBridgeProvider.overrideWithValue(fakeBridge),
            beginnerHomeProvider.overrideWithBuild(
              (_, _) => const BeginnerHomeProps(
                profiles: {
                  '1': BeginnerProfilePreset(
                    lanes: [
                      ProxyLane(
                        scene: LaneScene.ai,
                        enable: true,
                        target: BeginnerProxyTarget(
                          groupName: 'PROXY',
                          proxyName: 'US-Clean-01',
                          countryCode: 'US',
                        ),
                      ),
                    ],
                  ),
                },
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(aiShieldRuntimeProvider.notifier)
            .recordHostSnapshot(mockSnap);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData.dark(useMaterial3: true),
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(1100, 1700),
                  disableAnimations: true,
                ),
                child: AiShieldView(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        void assertZeroSsafeBrand() {
          for (final element in find.byType(Text).evaluate()) {
            final widget = element.widget as Text;
            final content = widget.data ?? widget.textSpan?.toPlainText() ?? '';
            expect(content.toUpperCase(), isNot(contains('SSAFE')));
          }
        }

        // Tab 1: Cockpit v7 3-layer progressive overview (Hero Card + 3 Tonal Cards + Expandable Drawer)
        expect(find.text('AI 软件实时连接去向'), findsOneWidget);
        expect(find.text('环境与 IP 纯净度体检'), findsOneWidget);
        expect(find.text('受护 AI 软件与终端'), findsOneWidget);
        expect(find.text('AI 隐私遥测静默'), findsOneWidget);
        expect(find.text('双通道响应与稳定性示波仪'), findsNothing);
        await tester.ensureVisible(
          find.byKey(const ValueKey('ai-advanced-drawer')),
        );
        await tester.tap(find.byKey(const ValueKey('ai-advanced-drawer')));
        await tester.pumpAndSettle();
        expect(find.text('双通道响应与稳定性示波仪'), findsOneWidget);
        expect(find.text('实时连接分流与防泄漏仪'), findsOneWidget);
        assertZeroSsafeBrand();

        // Tab 2: Purity & IP Risk Audit (1-click direct drill-down from Audit card '详情 ›')
        final auditDetailFinder = find.descendant(
          of: find.byKey(const ValueKey('ai-pillar-audit')),
          matching: find.text('详情 ›'),
        );
        await tester.ensureVisible(auditDetailFinder);
        await tester.tap(auditDetailFinder);
        await tester.pumpAndSettle();
        expect(find.text('12 项全链路纯净度与 IP 风控体检中心'), findsOneWidget);
        expect(find.text('出口 IP 纯净度与匿名属性透视'), findsOneWidget);
        expect(find.text('本机环境安全归因（满分 100 权重扣分模型）'), findsOneWidget);
        assertZeroSsafeBrand();

        // Tab 3: 3-Layer Defense & Channels
        await tester.tap(find.text('三层防线与选线'));
        await tester.pumpAndSettle();
        expect(find.text('第一层 · 专属通道锁死'), findsOneWidget);
        expect(find.text('第二层 · 应用防越狱隔离'), findsOneWidget);
        expect(find.text('第三层 · 硬件与环境纯净'), findsOneWidget);
        expect(find.text('程序坞单图标无感启动守护'), findsOneWidget);
        assertZeroSsafeBrand();

        // Tab 4: AI Apps & Safe Launcher (Cautious Antigravity restart label)
        await tester.tap(find.text('AI 应用与启动'));
        await tester.pumpAndSettle();
        expect(find.text('受护 AI 应用与终端实时连接总览'), findsOneWidget);
        expect(find.text('安全重启'), findsOneWidget);
        expect(find.text('安全重启（需确认）'), findsOneWidget);
        assertZeroSsafeBrand();

        // Tab 5: 4-Layer Telemetry Shield Matrix
        await tester.tap(find.text('四层遥测静默'));
        await tester.pumpAndSettle();
        expect(find.text('一键关闭全部本机遥测'), findsOneWidget);
        expect(find.text('一键无损还原'), findsOneWidget);
        expect(find.text('层1 账号/面板'), findsWidgets);
        expect(find.text('层4 实盘校验'), findsWidgets);
        assertZeroSsafeBrand();

        // Tab 6: Logs & Backups + 30s Quick Guide Drawer + Standard Mode
        await tester.tap(find.text('动态日志与快照'));
        await tester.pumpAndSettle();
        expect(find.text('实时观测日志、状态机事件与无损备份中心'), findsOneWidget);
        assertZeroSsafeBrand();

        await tester.tap(find.text('30 秒看懂'));
        await tester.pumpAndSettle();
        expect(find.text('30 秒图解指南与术语对照'), findsOneWidget);
        assertZeroSsafeBrand();
      },
      skip: !hasEngine,
    );
  });
}
