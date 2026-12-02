import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 「AI 应用与启动」子页签：完整保全原版三分组实时连接监测（异常置顶 · 运行受护双列 · 待命三列）、
/// Codex 子进程 `~/.zshrc` 防覆盖守卫、一键受保护启动与专口门控安全重启。
class AiAppsLauncherTab extends ConsumerWidget {
  const AiAppsLauncherTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final host = runtime.hostSnapshot;

    final apps = host?.protectedApps ?? _fallbackApps(summary.dedicatedPort);
    final installedApps = apps.where((a) => a.installed).toList();
    final issueApps = installedApps.where((a) => a.hasSocketIssue).toList();
    final healthyRunning = installedApps
        .where((a) => a.running && !a.hasSocketIssue)
        .toList();
    final standbyApps = installedApps.where((a) => !a.running).toList();
    final uninstalledCount = apps.length - installedApps.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Header Card
        MorewaterPanel(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '受护 AI 应用与终端实时连接总览',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '自动识别本机桌面端与命令行工具，实时统计每款应用的专口、虚拟网卡、本机与日常连接数。',
                      style: TextStyle(color: theme.soft, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (Platform.isMacOS) ...[
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.ink,
                    side: BorderSide(color: theme.line),
                  ),
                  onPressed: runtime.isHostBusy
                      ? null
                      : () => ctrl.refreshHostStatus(),
                  child: const Text(
                    '刷新连接',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.glow,
                    foregroundColor: const Color(0xFF041017),
                  ),
                  onPressed: runtime.isHostBusy
                      ? null
                      : () => ctrl.syncHostSandbox(),
                  child: const Text(
                    '同步命令行隔离',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 2. Codex & Subshell ~/.zshrc Proxy Clobber Guard Card
        _buildCodexClobberGuardCard(
          theme: theme,
          host: host,
          isHostBusy: runtime.isHostBusy,
          dedicatedPort: summary.dedicatedPort,
          ctrl: ctrl,
        ),
        const SizedBox(height: 12),
        // 3. Group 1: Running Apps Needing Attention (Pinned Top)
        if (issueApps.isNotEmpty) ...[
          MorewaterPanel(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MorewaterPulseDot(color: theme.sand, size: 8),
                        const SizedBox(width: 8),
                        Text(
                          '连接提醒 · 建议切入专口（${issueApps.length} 款）',
                          style: TextStyle(
                            color: theme.sand,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '这些进程可能是在开启专口前启动的，安全重启即可锁定固定海外专线',
                      style: TextStyle(color: theme.muted, fontSize: 10.5),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final app in issueApps)
                      SizedBox(
                        width: 400,
                        child: _buildAppCard(
                          context: context,
                          theme: theme,
                          app: app,
                          highlighted: true,
                          isHostBusy: runtime.isHostBusy,
                          ctrl: ctrl,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        // 4. Group 2: Healthy Running Protected Apps (2-Column)
        if (healthyRunning.isNotEmpty) ...[
          MorewaterPanel(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '正在运行受护（${healthyRunning.length} 款）',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '活跃连接经专口隔离或处于安全静默态',
                      style: TextStyle(color: theme.muted, fontSize: 10.5),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final app in healthyRunning)
                      SizedBox(
                        width: 400,
                        child: _buildAppCard(
                          context: context,
                          theme: theme,
                          app: app,
                          highlighted: false,
                          isHostBusy: runtime.isHostBusy,
                          ctrl: ctrl,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        // 5. Group 3: Standby Installed Apps (Compact 3-Column)
        MorewaterPanel(
          deep: true,
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '已安装待命入口（${standbyApps.length} 款）',
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (uninstalledCount > 0)
                    Text(
                      '已自动隐藏 $uninstalledCount 款本机未安装工具',
                      style: TextStyle(color: theme.muted, fontSize: 10.5),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (standbyApps.isEmpty)
                Text(
                  '所有已安装 AI 工具当前均在运行中。',
                  style: TextStyle(color: theme.soft, fontSize: 11.5),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final app in standbyApps)
                      SizedBox(
                        width: 262,
                        child: _buildStandbyTile(
                          theme: theme,
                          app: app,
                          isHostBusy: runtime.isHostBusy,
                          ctrl: ctrl,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCodexClobberGuardCard({
    required MorewaterTheme theme,
    required AiHostProtectionSnapshot? host,
    required bool isHostBusy,
    required int dedicatedPort,
    required AiShieldController ctrl,
  }) {
    final clobbers = host?.shellClobberCount ?? 0;
    final hasClobber = clobbers > 0;
    final sbOk =
        host?.sandboxInstalled == true &&
        (host?.installedWrappers.contains('codex') ?? false);
    final accent = hasClobber ? theme.sand : theme.aqua;

    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: 17,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Codex / 子进程 Shell 代理防覆盖守卫',
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  hasClobber
                      ? '发现 $clobbers 处无条件覆盖'
                      : '子进程环境健康',
                  style: TextStyle(
                    color: accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _statusChip(
                theme,
                '桌面启动注入：--disable-quic + NODE_USE_ENV_PROXY=1',
                true,
              ),
              _statusChip(
                theme,
                hasClobber
                    ? 'Shell 脚本：${host!.shellClobberFiles.join('、')} 写死日常端口'
                    : 'Shell 脚本：未冲掉子进程专口',
                !hasClobber,
              ),
              _statusChip(
                theme,
                sbOk ? 'CLI 沙盒：已锁定 :$dedicatedPort' : 'CLI 沙盒：可一键同步',
                sbOk,
              ),
            ],
          ),
          if (hasClobber) ...[
            const SizedBox(height: 8),
            Text(
              '检测到 Shell 启动脚本中写死了无条件 `export HTTP_PROXY=...`，会导致桌面端拉起登录或执行子进程时将 AI 专口冲回日常端口。'
              '点击下方按钮可自动 SHA-256 备份并无损改为 `\${HTTP_PROXY:-...}` 防覆盖写法（不影响普通终端）。',
              style: TextStyle(
                color: theme.soft,
                fontSize: 11,
                height: 1.38,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (hasClobber && Platform.isMacOS)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.sand,
                    foregroundColor: const Color(0xFF041017),
                  ),
                  onPressed: isHostBusy ? null : ctrl.fixHostShellClobber,
                  child: const Text(
                    '备份并防覆盖修复 ~/.zshrc',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.ink,
                  side: BorderSide(color: theme.line),
                ),
                onPressed: ctrl.copySafeZshrcSnippet,
                child: const Text(
                  '复制防覆盖写法',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.ink,
                  side: BorderSide(color: theme.line),
                ),
                onPressed: ctrl.copyShellProxyEnv,
                child: const Text(
                  '复制单次终端专口命令',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAppCard({
    required BuildContext context,
    required MorewaterTheme theme,
    required AiProtectedAppStatus app,
    required bool highlighted,
    required bool isHostBusy,
    required AiShieldController ctrl,
  }) {
    final s = app.sockets;
    final sockLine = s.tunFakeIp > 0
        ? '专口 ${s.dedicated} · 虚拟网卡 ${s.tunFakeIp} · 本机 ${s.local} · 日常 ${s.everyday}'
        : '专口 ${s.dedicated} · 本机 ${s.local} · 日常 ${s.everyday} · 其他 ${s.offGuard}';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.54),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlighted ? theme.sand.withValues(alpha: 0.5) : theme.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.panelActive,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: theme.line),
                ),
                child: Text(
                  app.displayName.characters.first.toUpperCase(),
                  style: TextStyle(
                    color: theme.glow,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            app.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${app.categoryLabel} · ${app.pidCount} 进程',
                          style: TextStyle(
                            color: theme.muted,
                            fontSize: 10,
                            fontFeatures: const [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      app.statusSummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: highlighted ? theme.sand : theme.soft,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: Text(
                  sockLine,
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 10.5,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (app.cliWrapperName != null)
                TextButton(
                  onPressed: () =>
                      ctrl.copyCliWrapperCommand(app.cliWrapperName!),
                  style: TextButton.styleFrom(
                    foregroundColor: theme.glow,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('复制安全命令', style: TextStyle(fontSize: 11)),
                ),
              if (app.canLaunchGui && Platform.isMacOS)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: app.isActiveCurrentIde
                        ? theme.sand
                        : theme.ink,
                    side: BorderSide(
                      color: app.isActiveCurrentIde
                          ? theme.sand.withValues(alpha: 0.5)
                          : theme.line,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: isHostBusy
                      ? null
                      : () => ctrl.safeRestartById(
                          targetId: app.id,
                          displayName: app.displayName,
                          isActiveCurrentIde: app.isActiveCurrentIde,
                        ),
                  child: Text(
                    app.isActiveCurrentIde ? '安全重启（需确认）' : '安全重启',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStandbyTile({
    required MorewaterTheme theme,
    required AiProtectedAppStatus app,
    required bool isHostBusy,
    required AiShieldController ctrl,
  }) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  app.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  app.categoryLabel,
                  style: TextStyle(color: theme.muted, fontSize: 10),
                ),
              ],
            ),
          ),
          if (app.canLaunchGui && Platform.isMacOS)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.glow,
                side: BorderSide(color: theme.glow.withValues(alpha: 0.45)),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: isHostBusy
                  ? null
                  : () => ctrl.launchProtectedHostApp(app.id),
              child: const Text(
                '受保护启动',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
              ),
            )
          else if (app.cliWrapperName != null)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.ink,
                side: BorderSide(color: theme.line),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                visualDensity: VisualDensity.compact,
              ),
              onPressed: () => ctrl.copyCliWrapperCommand(app.cliWrapperName!),
              child: const Text(
                '复制命令',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusChip(MorewaterTheme theme, String label, bool ok) {
    final c = ok ? theme.aqua : theme.sand;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: c,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  List<AiProtectedAppStatus> _fallbackApps(int port) {
    return [
      AiProtectedAppStatus(
        id: 'claudeCode',
        displayName: 'Claude Code',
        categoryLabel: '终端命令行',
        installed: true,
        running: false,
        pidCount: 0,
        canLaunchGui: false,
        cliWrapperName: 'claude',
        isActiveCurrentIde: false,
        severity: 'idle',
        statusSummary: '可通过专口 127.0.0.1:$port 启动',
      ),
      AiProtectedAppStatus(
        id: 'codexCLI',
        displayName: 'Codex 命令行',
        categoryLabel: '终端命令行',
        installed: true,
        running: false,
        pidCount: 0,
        canLaunchGui: false,
        cliWrapperName: 'codex',
        isActiveCurrentIde: false,
        severity: 'idle',
        statusSummary: '可通过专口 127.0.0.1:$port 启动',
      ),
    ];
  }
}
