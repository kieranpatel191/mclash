import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_telemetry_charts.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_topology_3d_stage.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// AI 护航 v6 四层渐进式披露主视图（围绕四大正交核心板块构建）：
/// 1) 首屏主角：总汇实时动态交互状态机 + Morewater 水脉流向轨 + 四大核心板块交互卡片；
/// 2) 模块化工作区：点击 ① AI 专线护航 / ② AI 环境与 IP 检测 / ③ 自动断网保护 / ④ AI 隐私遥测静默，
///    原位切换展示该板块的核心操作与实时状态（并支持一键进入对应全屏专页）；
/// 3) 自然下拉常驻区：双通道响应示波仪 + 实时连接分流计数表（滚屏直看，不折叠）；
/// 4) 底部低频折叠区：动态状态机事件流与 SHA-256 配置备份还原（默认收起）。
class AiCockpitTab extends ConsumerStatefulWidget {
  const AiCockpitTab({super.key});

  @override
  ConsumerState<AiCockpitTab> createState() => _AiCockpitTabState();
}

class _AiCockpitTabState extends ConsumerState<AiCockpitTab> {
  AiMasterStageNode? _selectedNode = AiMasterStageNode.escort;
  bool _wasTripped = false;
  bool _logsBackupExpanded = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(aiCockpitComputedProvider).circuitTripped) {
      _wasTripped = true;
      _selectedNode = AiMasterStageNode.killSwitch;
    }
  }

  void _toggleNode(AiMasterStageNode node) {
    setState(() {
      _selectedNode = _selectedNode == node ? null : node;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final cockpit = ref.watch(aiCockpitComputedProvider);
    final cfg = ref.watch(aiShieldConfigProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final host = runtime.hostSnapshot;

    // 当自动断网保护跳闸时，通过监听状态跃迁将工作区切换至「③ 自动断网保护」，保持 build() 纯声明式无状态突变。
    // 仅当真正触发手动/防漏紧急拉闸（emergencyKillSwitch == true）时才自动展开板块 ③；
    // 普通节点探活超时绝不自动跳到「自动断网保护总开关」，杜绝诱导用户误关防漏总保险丝！
    ref.listen<bool>(
      aiShieldLiveSummaryProvider.select((s) => s.emergencyKillSwitch),
      (prev, next) {
        if (next && prev != true && mounted) {
          setState(() {
            _wasTripped = true;
            _selectedNode = AiMasterStageNode.killSwitch;
          });
        } else if (!next && _wasTripped && mounted) {
          setState(() {
            _wasTripped = false;
            if (_selectedNode == AiMasterStageNode.killSwitch) {
              _selectedNode = null;
            }
          });
        }
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ================= ZONE 1: 总汇实时动态交互状态机 + 四大核心板块 =================
        AiTopology3dStage(
          summary: summary,
          cockpit: cockpit,
          host: host,
          selectedNode: _selectedNode,
          onSelectNode: _toggleNode,
          onSelectTab: ctrl.selectTab,
          onToggleMaster: () {
            if (summary.enabled) {
              ctrl.disableAiShield();
            } else {
              ctrl.enableAiShield(context: context);
            }
          },
          onToggleKillSwitch: () {
            if (summary.emergencyKillSwitch) {
              ctrl.disengageEmergencyKillSwitch(context: context);
            } else {
              ctrl.engageEmergencyKillSwitch(context: context);
            }
          },
          onTapExitNode: () => showAiNodePickerSheet(context, ref),
        ),

        // ================= ZONE 2: 四大板块模块化工作区（点 ①/②/③/④ 切换） =================
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _selectedNode == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: _ActivePillarWorkspace(
                    pillar: _selectedNode!,
                    theme: theme,
                    summary: summary,
                    runtime: runtime,
                    cockpit: cockpit,
                    cfg: cfg,
                    ctrl: ctrl,
                    onClose: () => setState(() => _selectedNode = null),
                    onPickRoute: () => showAiNodePickerSheet(context, ref),
                  ),
                ),
        ),

        // ================= ZONE 3: 自然下拉常驻遥测（不折叠，滚屏直接看） =================
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                '实时运行遥测（常驻直观展示，向下滚动直接查看）',
                style: TextStyle(
                  color: theme.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '采样周期 5s · 零明文 IP 留存',
                style: TextStyle(
                  color: theme.muted,
                  fontSize: 12,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final osc = AiLatencyOscilloscope(
              history: runtime.telemetryHistory,
              circuitTripped: cockpit.circuitTripped,
              light: cockpit.light,
              currentDedicatedMs: cockpit.dedicatedLatencyMs,
              currentEverydayMs: cockpit.everydayLatencyMs,
            );
            final split = AiConnectionSplitMeter(
              sockets: cockpit.sockets,
              onTapApps: () => ctrl.selectTab(AiShieldSubTab.appsLauncher),
            );
            if (constraints.maxWidth < 840) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [osc, const SizedBox(height: 16), split],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 14, child: osc),
                  const SizedBox(width: 16),
                  Expanded(flex: 10, child: split),
                ],
              ),
            );
          },
        ),

        // ================= ZONE 4: 底部低频折叠栏（默认收起） =================
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                '低频运维记录（默认折叠收纳）',
                style: TextStyle(
                  color: theme.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '按需展开',
                style: TextStyle(color: theme.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        _SelectiveAccordionCard(
          key: const ValueKey('ai-accordion-logs-backup'),
          theme: theme,
          title:
              '动态状态机事件流与 SHA-256 备份快照账本（事件 ${runtime.statusEvents.length} 条 · 备份 ${host?.backupEntryCount ?? 0} 份）',
          actionHint: _logsBackupExpanded ? '收起记录 ▴' : '展开记录与备份 ▾',
          expanded: _logsBackupExpanded,
          onToggle: () =>
              setState(() => _logsBackupExpanded = !_logsBackupExpanded),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (runtime.statusEvents.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    '当前暂无异常状态跃迁事件；开启护航、运行体检、自动断网或同步遥测时将自动脱敏记录。',
                    style: TextStyle(color: theme.muted, fontSize: 12),
                  ),
                )
              else
                for (final ev in runtime.statusEvents.take(5))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      '${ev.title} — ${ev.detail}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: theme.soft, fontSize: 12.5),
                    ),
                  ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  if (host?.hasBackupManifest == true)
                    MorewaterStateCapsule(
                      label: '从 SHA-256 备份逐字节还原客户端配置',
                      showIndicator: false,
                      busy: runtime.isHostBusy,
                      onTap: runtime.isHostBusy
                          ? null
                          : ctrl.restoreHostTelemetryBaseline,
                    )
                  else
                    const SizedBox.shrink(),
                  MorewaterStateCapsule(
                    label: '打开动态日志与快照专页 ›',
                    showIndicator: false,
                    onTap: () => ctrl.selectTab(AiShieldSubTab.logsBackups),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 四大板块模块化工作区：紧邻总汇状态机下方原位切换，承载对应板块的高频控制与深度专页入口。
class _ActivePillarWorkspace extends ConsumerWidget {
  final AiMasterStageNode pillar;
  final MorewaterTheme theme;
  final AiShieldLiveSummary summary;
  final AiShieldRuntimeState runtime;
  final AiCockpitComputedState cockpit;
  final AiShieldConfig cfg;
  final AiShieldController ctrl;
  final VoidCallback onClose;
  final VoidCallback onPickRoute;

  const _ActivePillarWorkspace({
    required this.pillar,
    required this.theme,
    required this.summary,
    required this.runtime,
    required this.cockpit,
    required this.cfg,
    required this.ctrl,
    required this.onClose,
    required this.onPickRoute,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: theme.isDark ? const Color(0xFF0D131B) : theme.panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: theme.glow.withValues(alpha: theme.isDark ? 0.24 : 0.18),
        ),
      ),
      child: switch (pillar) {
        AiMasterStageNode.escort => _buildEscortWorkspace(context),
        AiMasterStageNode.audit => _buildAuditWorkspace(context),
        AiMasterStageNode.killSwitch => _buildKillSwitchWorkspace(context),
        AiMasterStageNode.telemetry => _buildTelemetryWorkspace(context, ref),
      },
    );
  }

  // ---------------- 板块 ①：AI 专线护航（核心主业） ----------------
  Widget _buildEscortWorkspace(BuildContext context) {
    final host = runtime.hostSnapshot;
    final apps = host?.protectedApps ?? const <AiProtectedAppStatus>[];
    final installedApps = apps.where((a) => a.installed).toList();
    final country = (summary.exitCountry ?? 'US').toUpperCase();
    final countries = ctrl.availableAiCountries();
    final nodeLabel = summary.activeCustomProxy != null
        ? stripLeadingFlagEmoji(summary.activeCustomProxy!.name)
        : (summary.activeExitNode != null && summary.activeExitNode != 'REJECT'
              ? stripLeadingFlagEmoji(summary.activeExitNode!)
              : (summary.pinnedNode != null
                    ? stripLeadingFlagEmoji(summary.pinnedNode!)
                    : '点击选择海外代理'));

    final leftCard = _WorkspaceSubCard(
      theme: theme,
      title: '当前专属通道与固定出口',
      rightBadge: '127.0.0.1:${summary.dedicatedPort}',
      rightBadgeColor: theme.glow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _actionRow(
            title: '当前锁定海外出口',
            subtitle: '支持美/日/新/英/韩多国秒切、粘贴静态家宽与两跳中转',
            actionLabel: '$country · $nodeLabel ›',
            active: summary.enabled && !cockpit.circuitTripped,
            onTap: onPickRoute,
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in countries.take(6))
                  MorewaterMicroPill(
                    label: item.count > 0
                        ? '${item.countryCode} ${item.label} (${item.count})'
                        : '${item.countryCode} ${item.label}',
                    accentColor: country == item.countryCode
                        ? theme.glow
                        : null,
                    onTap: summary.isBusy
                        ? null
                        : () => ctrl.quickSwitchAiCountry(
                            item.countryCode,
                            context: context,
                          ),
                  ),
              ],
            ),
          ),
          _toggleRow(
            title: '浏览器登录鉴权域（auth0 / claude.ai）同出口绑定',
            enabled: cfg.pinBrowserAuthDomains,
            onTap: () => ctrl.updateShieldConfig(
              (c) => c.copyWith(pinBrowserAuthDomains: !c.pinBrowserAuthDomains),
              context: context,
            ),
          ),
          if (Platform.isMacOS)
            _toggleRow(
              title: '程序坞原版单图标无感启动接管',
              enabled: host?.desktopTakeoverActive == true,
              onTap: runtime.isHostBusy
                  ? null
                  : () => ctrl.toggleDesktopTakeover(
                      !(host?.desktopTakeoverActive ?? false),
                    ),
            )
          else
            _actionRow(
              title: '终端会话专口代理变量',
              subtitle: '一键复制 HTTPS_PROXY=http://127.0.0.1:${summary.dedicatedPort}',
              actionLabel: '复制变量',
              onTap: ctrl.copyShellProxyEnv,
            ),
        ],
      ),
    );

    final rightCard = _WorkspaceSubCard(
      theme: theme,
      title: installedApps.isEmpty
          ? '受护 AI 软件与终端接入'
          : '我的受护 AI 软件（本机已装 ${installedApps.length} 款）',
      rightBadge: '一键带专口启动',
      child: installedApps.isEmpty
          ? Column(
              children: [
                _kvRow(
                  left: 'Claude / ChatGPT / Cursor / Antigravity',
                  right: summary.enabled ? '专口已就绪' : '开启后自动守护',
                ),
                _actionRow(
                  title: '命令行终端（claude / codex / agy）',
                  subtitle: '复制当前专口环境变量在任意终端使用',
                  actionLabel: '复制专口命令',
                  onTap: ctrl.copyShellProxyEnv,
                ),
              ],
            )
          : Column(
              children: [
                for (final app in installedApps.take(3))
                  _actionRow(
                    title: app.displayName,
                    subtitle: app.running
                        ? '运行中 · 专口 ${app.sockets.dedicated} 条连接${app.isActiveCurrentIde ? "（当前窗口）" : ""}'
                        : '当前待命 · 点击自动注入 :${summary.dedicatedPort} 专口启动',
                    actionLabel: app.running
                        ? (app.isActiveCurrentIde ? '安全重启（需确认）' : '切到前台')
                        : '安全打开',
                    onTap: runtime.isHostBusy
                        ? null
                        : () {
                            if (app.running && app.isActiveCurrentIde) {
                              ctrl.safeRestartById(
                                targetId: app.id,
                                displayName: app.displayName,
                                isActiveCurrentIde: true,
                              );
                            } else {
                              ctrl.launchProtectedHostApp(app.id);
                            }
                          },
                  ),
              ],
            ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _workspaceHeader(
          accent: theme.glow,
          title: '① AI 专线护航 · 固定海外通道与受护软件安全接管',
          subtitle:
              '把 Claude / Cursor / Antigravity / Codex 锁定在独立 :${summary.dedicatedPort} 纯净海外专线，与日常上网彻底隔离',
          actions: [
            MorewaterStateCapsule(
              label: '粘贴家宽 / 更换节点',
              showIndicator: false,
              onTap: onPickRoute,
            ),
            MorewaterStateCapsule(
              label: 'AI 应用与启动专页 ›',
              tone: MorewaterCapsuleTone.active,
              showIndicator: false,
              onTap: () => ctrl.selectTab(AiShieldSubTab.appsLauncher),
            ),
            MorewaterMicroPill(label: '收起 ✕', onTap: onClose),
          ],
        ),
        const SizedBox(height: 16),
        _twoColGrid(leftCard, rightCard),
      ],
    );
  }

  // ---------------- 板块 ②：AI 环境与 IP 检测（准入与诊断） ----------------
  Widget _buildAuditWorkspace(BuildContext context) {
    final purity = summary.purity;
    final checks = runtime.latestReport?.domainChecks ?? const <AiDomainCheck>[];
    final host = runtime.hostSnapshot;
    final envScore = (100 - cockpit.localRiskPenalty).clamp(0, 100);
    final ipv6Count = host?.ipv6EnabledCount ?? 0;

    final leftCard = _WorkspaceSubCard(
      theme: theme,
      title: '出口 IP 纯净度与 6 大 AI 域一致性',
      rightBadge: purity?.score != null
          ? '${purity!.tier.label} 级 (${purity.score}分)'
          : '待运行体检',
      rightBadgeColor: theme.sand,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          AiPuritySpectrumBar(activeTier: purity?.tier ?? AiPurityTier.a),
          const SizedBox(height: 8),
          _kvRow(
            left: '线路属性与地区合规（拦截 HK/CN/RU）',
            right: purity != null
                ? '${purity.regionLabel} · ${purity.lineTypeLabel}'
                : '${(summary.exitCountry ?? "US").toUpperCase()} · 点击上方按钮核验',
          ),
          _kvRow(
            left: 'api.anthropic / claude.ai / auth0 / chatgpt',
            right: checks.isEmpty
                ? '尚未运行本轮 6 域主动核验'
                : '${summary.consistentCount ?? 0}/${summary.totalDomains} 同出口直达',
            rightColor:
                (summary.consistentCount != null &&
                    summary.consistentCount == summary.totalDomains)
                ? theme.aqua
                : null,
          ),
        ],
      ),
    );

    final rightCard = _WorkspaceSubCard(
      theme: theme,
      title: '本机用户环境风控检查（满分 100 权重模型）',
      rightBadge: '$envScore 分 · ${cockpit.localRiskGrade}',
      rightBadgeColor: cockpit.localRiskPenalty == 0 ? theme.aqua : theme.sand,
      child: Column(
        children: [
          _actionRow(
            title: '物理网卡公网 IPv6 双栈旁路（AI 平台可见）',
            subtitle: ipv6Count == 0
                ? '活跃物理网卡均无公网 IPv6 旁路，杜绝真实地区暴露'
                : '检测到 $ipv6Count 块网卡开启公网 IPv6，存在双栈地区分裂风险',
            actionLabel: ipv6Count == 0 ? '0 块开启 · 已防漏' : '一键关闭 IPv6',
            active: ipv6Count == 0,
            onTap: ((Platform.isMacOS || Platform.isWindows) &&
                    ipv6Count > 0 &&
                    !runtime.isHostBusy)
                ? ctrl.disableHostIpv6
                : null,
          ),
          _kvRow(
            left: 'AI 网址安全加密解析防污染（AI 平台可见）',
            right: summary.emergencyKillSwitch ? '已暂停解析防泄密' : '海外专线加密解析',
          ),
          _actionRow(
            title: '系统自动时区锁与多国时区同步（免重复输密码）',
            subtitle: host?.autoTimeZoneActive == true
                ? '当前 ${host?.timeZoneId ?? "Local"} · 自动时区未关（Wi-Fi 定位可能切回国内）'
                : '当前 ${host?.timeZoneId ?? "Local"}${host?.autoTimeZoneActive == false ? " · 自动时区已关闭锁死" : ""}',
            actionLabel: host?.autoTimeZoneActive == true ? '一键锁死时区' : '已锁定',
            active: host?.autoTimeZoneActive == false &&
                isCompliantOverseasTimeZone(host?.timeZoneId ?? ''),
            onTap: ((Platform.isMacOS || Platform.isWindows) &&
                    !runtime.isHostBusy)
                ? () => ctrl.executeQuickAction('lock_timezone', context: context)
                : null,
          ),
          if (Platform.isMacOS || Platform.isWindows)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in kAiTimeZonePresets)
                    MorewaterMicroPill(
                      label: preset.shortLabel,
                      accentColor:
                          normalizeHostTimeZoneId(host?.timeZoneId ?? '') ==
                                  preset.timeZoneId &&
                              host?.autoTimeZoneActive != true
                          ? theme.aqua
                          : null,
                      onTap: runtime.isHostBusy
                          ? null
                          : () => ctrl.setHostTimeZone(
                              preset.timeZoneId,
                              disableAuto: !preset.isRestoreDomestic,
                            ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _workspaceHeader(
          accent: theme.sand,
          title: '② AI 环境与 IP 检测 · 出口纯净度与本机 100 分风控体检',
          subtitle: '全程仅在函数局部栈内存做相等性比对，绝不展示或落盘任何明文公网 IP',
          actions: [
            MorewaterStateCapsule(
              label: '复制给 Agent 修复环境',
              showIndicator: false,
              onTap: ctrl.copyAgentRepairPrompt,
            ),
            MorewaterStateCapsule(
              label: '复制脱敏体检报告',
              showIndicator: false,
              onTap: ctrl.copyRedactedAuditReport,
            ),
            MorewaterStateCapsule(
              label: summary.isAuditing ? '正在体检…' : '立即运行 12 项体检',
              showIndicator: false,
              busy: summary.isAuditing,
              onTap: summary.isAuditing ? null : ctrl.runAuditAndEnforceGate,
            ),
            MorewaterStateCapsule(
              label: '纯净度与 IP 体检专页 ›',
              tone: MorewaterCapsuleTone.active,
              showIndicator: false,
              onTap: () => ctrl.selectTab(AiShieldSubTab.purityAudit),
            ),
            MorewaterMicroPill(label: '收起 ✕', onTap: onClose),
          ],
        ),
        const SizedBox(height: 16),
        _twoColGrid(leftCard, rightCard),
      ],
    );
  }

  // ---------------- 板块 ③：自动断网保护（兜底保险丝） ----------------
  Widget _buildKillSwitchWorkspace(BuildContext context) {
    const coral = Color(0xFFEE8A82);
    final host = runtime.hostSnapshot;
    final broken = cockpit.circuitTripped;
    final killEngaged = summary.emergencyKillSwitch;

    final leftCard = _WorkspaceSubCard(
      theme: theme,
      title: '自动断网触发条件与总开关（可随时开启或关闭）',
      rightBadge: killEngaged
          ? '已跳闸锁死中'
          : (broken
                ? '断线已熔断'
                : (cfg.strictFailClosed ? '已开启守护' : '已关闭断网保护')),
      rightBadgeColor: broken
          ? coral
          : (cfg.strictFailClosed ? theme.aqua : theme.muted),
      child: Column(
        children: [
          _toggleRow(
            title: '自动断网保护总开关（节点掉线 / IP 受限或分裂 / DNS 泄露即断流）',
            enabled: cfg.strictFailClosed,
            onTap: () => ctrl.updateShieldConfig(
              (c) => c.copyWith(strictFailClosed: !c.strictFailClosed),
              context: context,
            ),
          ),
          _kvRow(
            left: '断网保护期间锁死 AI 流量与防解析泄漏（0ms REJECT + 零真实 IP 返回）',
            right: cfg.strictFailClosed || killEngaged ? '联动生效' : '随总开关停用',
            rightColor:
                cfg.strictFailClosed || killEngaged ? theme.aqua : theme.muted,
          ),
          _kvRow(
            left: '关闭总开关时的降级行为',
            right: cfg.strictFailClosed ? '宁断勿漏 (REJECT)' : '平滑回退常规代理',
          ),
        ],
      ),
    );

    final rightCard = _WorkspaceSubCard(
      theme: theme,
      title: '防暗道偷跑与命令行内核网络牢笼',
      rightBadge: Platform.isMacOS
          ? '${host?.installedWrappers.length ?? 0}/3 包装器已同步'
          : '专口防穿透就绪',
      child: Column(
        children: [
          _toggleRow(
            title: '启用 AI 独立隔离通道并防止浏览器高速协议绕过',
            enabled: cfg.dedicatedIngressEnabled,
            onTap: () => ctrl.updateShieldConfig(
              (c) => c.copyWith(
                dedicatedIngressEnabled: !c.dedicatedIngressEnabled,
              ),
              context: context,
            ),
          ),
          if (Platform.isMacOS)
            _toggleRow(
              title: '命令行工具防漏网围栏（防止 claude / codex / agy 绕过专线直连）',
              enabled: host?.sandboxInstalled == true && (host?.sandboxEnabled ?? true),
              onTap: runtime.isHostBusy
                  ? null
                  : () => ctrl.syncHostSandbox(
                      enable: !(host?.sandboxEnabled ?? false),
                    ),
            )
          else
            _kvRow(
              left: '终端与桌面端防直连穿透',
              right: '专口 + 顶层规则双锁',
            ),
          _kvRow(
            left: '单家宽唯一出口防漂移策略',
            right: '严格单点锁定 · 宁断勿漂移',
            rightColor: theme.aqua,
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _workspaceHeader(
          accent: broken ? coral : theme.aqua,
          title: '③ 自动断网保护 · 异常自动断流防漏门禁（Fail-Closed）',
          subtitle:
              '平时静默守护不打扰；一旦发生节点掉线、IP 漂移受限区或 DNS 旁路泄露，0ms 自动切断 AI 流量与 DNS（微信与日常网页照常上网）',
          actions: [
            MorewaterStateCapsule(
              key: const ValueKey('ai-emergency-kill-switch-btn'),
              label: killEngaged ? '解除断流锁死 · 恢复通道' : '应急手动断流锁死测试',
              tone: killEngaged
                  ? MorewaterCapsuleTone.warn
                  : MorewaterCapsuleTone.idle,
              showIndicator: killEngaged,
              busy: summary.isBusy,
              onTap: summary.isBusy
                  ? null
                  : () {
                      if (killEngaged) {
                        ctrl.disengageEmergencyKillSwitch(context: context);
                      } else {
                        ctrl.engageEmergencyKillSwitch(context: context);
                      }
                    },
            ),
            if (Platform.isMacOS)
              MorewaterStateCapsule(
                label: runtime.isHostBusy ? '同步中…' : '同步命令行内核沙盒',
                showIndicator: false,
                busy: runtime.isHostBusy,
                onTap: runtime.isHostBusy ? null : ctrl.syncHostSandbox,
              ),
            MorewaterStateCapsule(
              label: '三层防线与选线 ›',
              tone: MorewaterCapsuleTone.active,
              showIndicator: false,
              onTap: () => ctrl.selectTab(AiShieldSubTab.defenseChannels),
            ),
            MorewaterMicroPill(label: '收起 ✕', onTap: onClose),
          ],
        ),
        const SizedBox(height: 16),
        _twoColGrid(leftCard, rightCard),
      ],
    );
  }

  // ---------------- 板块 ④：AI 隐私遥测静默（客户端上报治理） ----------------
  Widget _buildTelemetryWorkspace(BuildContext context, WidgetRef ref) {
    const silver = Color(0xFFB8D4E8);
    final host = runtime.hostSnapshot;
    final bridge = ref.watch(aiHostProtectionBridgeProvider);
    final installedAgents =
        (host?.agents ?? const <AiHostAgentStatus>[])
            .where((a) => a.installed)
            .toList();

    final leftCard = _WorkspaceSubCard(
      theme: theme,
      title: installedAgents.isEmpty
          ? '主流 AI 软件四层遥测治理（支持 7 款客户端）'
          : '本机已安装 AI 软件遥测状态（${installedAgents.length} 款）',
      rightBadge: (host?.crashRiskCount ?? 0) == 0
          ? '0 处崩溃参数陷阱'
          : '发现 ${host!.crashRiskCount} 处陷阱',
      rightBadgeColor:
          (host?.crashRiskCount ?? 0) == 0 ? theme.aqua : const Color(0xFFEE8A82),
      child: installedAgents.isEmpty
          ? Column(
              children: [
                _kvRow(
                  left: 'Claude Code / Codex / Antigravity / Cursor / Orca',
                  right: cfg.blockAgentTelemetryDomains ? '网络层精确阻断已启' : '待开启',
                ),
                _kvRow(
                  left: '本地配置文件改写保护',
                  right: '改写前自动生成 SHA-256 逐字节快照',
                ),
              ],
            )
          : Column(
              children: [
                for (final agent in installedAgents.take(3))
                  _toggleRow(
                    title: '${agent.displayName}（${agent.statusLabel}）',
                    enabled: agent.telemetryProtected,
                    activeLabel: '四层已静默',
                    inactiveLabel: '点击静默',
                    onTap: runtime.isHostBusy
                        ? null
                        : () => ctrl.toggleSingleTelemetryAgent(
                            agent.id,
                            !agent.telemetryProtected,
                          ),
                  ),
                for (final claude in installedAgents.where(
                  (a) => a.id == 'claudeCode',
                ))
                  _actionRow(
                    title: 'Claude 网页隐私：claude.ai → Settings → Privacy 关掉「帮助改进 Claude」',
                    subtitle: claude.manualConfirmed
                        ? '已确认关闭云端训练共享 · 点击右侧可重新打开网页核对'
                        : '点此直达 Claude 隐私页关闭开关，并在四层矩阵点「✓ 我已关闭」',
                    actionLabel: claude.manualConfirmed
                        ? '✓ 云端已关 · 打开复核'
                        : '打开 Claude 隐私页 ↗',
                    active: claude.manualConfirmed,
                    onTap: () => ctrl.openExternalUrl(
                      claude.manualExternalUrl ??
                          'https://claude.ai/settings/data-privacy-controls',
                    ),
                  ),
              ],
            ),
    );

    final rightCard = _WorkspaceSubCard(
      theme: theme,
      title: '修改前自动备份保障与后台统计拦截',
      rightBadge: host?.hasBackupManifest == true
          ? '已备份 ${host!.backupEntryCount} 份基线'
          : '自动基线备份',
      child: Column(
        children: [
          _toggleRow(
            title: '自动拦截后台设备诊断与统计上报请求',
            enabled: cfg.blockAgentTelemetryDomains,
            onTap: () => ctrl.updateShieldConfig(
              (c) => c.copyWith(
                blockAgentTelemetryDomains: !c.blockAgentTelemetryDomains,
              ),
              context: context,
            ),
          ),
          _toggleRow(
            title: 'Claude 严格非必要流量静默模式',
            enabled: host?.claudeStrictMode == true,
            onTap: runtime.isHostBusy
                ? null
                : () => ctrl.toggleClaudeStrictMode(
                    !(host?.claudeStrictMode ?? false),
                  ),
          ),
          _actionRow(
            title: '全部 7 款软件「层1 ~ 层4」逐项核验矩阵与手动隐私清单',
            subtitle: '包含账号面板指引、本地配置、专口阻断与运行进程实盘回读',
            actionLabel: '打开四层矩阵 ›',
            onTap: () => ctrl.selectTab(AiShieldSubTab.telemetryMatrix),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _workspaceHeader(
          accent: silver,
          title: '④ AI 隐私遥测静默 · 查看与关闭各 AI 软件后台遥测上报',
          subtitle:
              '按「层1 账号面板 · 层2 本地配置与变量 · 层3 专口精确阻断 · 层4 进程实盘回读」治理 7 款客户端，写入前自动生成 SHA-256 备份',
          actions: [
            if (bridge.isSidecarAvailable)
              MorewaterStateCapsule(
                label: '一键无损还原配置',
                showIndicator: false,
                busy: runtime.isHostBusy,
                onTap: runtime.isHostBusy
                    ? null
                    : ctrl.restoreHostTelemetryBaseline,
              ),
            if (bridge.isSidecarAvailable)
              MorewaterStateCapsule(
                label: runtime.isHostBusy ? '正在静默…' : '一键关闭全部本机遥测',
                showIndicator: false,
                busy: runtime.isHostBusy,
                onTap: runtime.isHostBusy ? null : ctrl.applyHostTelemetryShield,
              ),
            MorewaterStateCapsule(
              label: '四层遥测静默 ›',
              tone: MorewaterCapsuleTone.active,
              showIndicator: false,
              onTap: () => ctrl.selectTab(AiShieldSubTab.telemetryMatrix),
            ),
            MorewaterMicroPill(label: '收起 ✕', onTap: onClose),
          ],
        ),
        const SizedBox(height: 16),
        _twoColGrid(leftCard, rightCard),
      ],
    );
  }

  Widget _workspaceHeader({
    required Color accent,
    required String title,
    required String subtitle,
    required List<Widget> actions,
  }) {
    return Container(
      padding: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.line)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: theme.ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(color: theme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
        ],
      ),
    );
  }

  Widget _twoColGrid(Widget left, Widget right) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 800) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [left, const SizedBox(height: 14), right],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: left),
              const SizedBox(width: 16),
              Expanded(child: right),
            ],
          ),
        );
      },
    );
  }

  Widget _kvRow({
    required String left,
    required String right,
    Color? rightColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.line.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              left,
              style: TextStyle(color: theme.soft, fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              right,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: rightColor ?? theme.ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toggleRow({
    required String title,
    required bool enabled,
    String activeLabel = '已开启',
    String inactiveLabel = '已关闭',
    VoidCallback? onTap,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.line.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(color: theme.soft, fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 8),
          MorewaterStateCapsule(
            label: enabled ? activeLabel : inactiveLabel,
            showIndicator: false,
            tone: enabled
                ? MorewaterCapsuleTone.aqua
                : MorewaterCapsuleTone.idle,
            onTap: onTap,
          ),
        ],
      ),
    );
  }

  Widget _actionRow({
    required String title,
    required String subtitle,
    required String actionLabel,
    bool active = false,
    VoidCallback? onTap,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.line.withValues(alpha: 0.5)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: theme.soft,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          MorewaterStateCapsule(
            label: actionLabel,
            showIndicator: false,
            tone: active
                ? MorewaterCapsuleTone.aqua
                : MorewaterCapsuleTone.idle,
            onTap: onTap,
          ),
        ],
      ),
    );
  }
}

class _WorkspaceSubCard extends StatelessWidget {
  final MorewaterTheme theme;
  final String title;
  final String? rightBadge;
  final Color? rightBadgeColor;
  final Widget child;

  const _WorkspaceSubCard({
    required this.theme,
    required this.title,
    this.rightBadge,
    this.rightBadgeColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 12),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: theme.line.withValues(alpha: 0.6)),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (rightBadge != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    rightBadge!,
                    style: TextStyle(
                      color: rightBadgeColor ?? theme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _SelectiveAccordionCard extends StatelessWidget {
  final MorewaterTheme theme;
  final String title;
  final String actionHint;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  const _SelectiveAccordionCard({
    super.key,
    required this.theme,
    required this.title,
    required this.actionHint,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    actionHint,
                    style: TextStyle(
                      color: expanded ? theme.glow : theme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Container(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: theme.line.withValues(alpha: 0.6)),
                ),
              ),
              child: child,
            ),
        ],
      ),
    );
  }
}
