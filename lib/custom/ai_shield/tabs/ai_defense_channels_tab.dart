import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_telemetry_charts.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 「三层防线与选线」子页签：用可视化选线舞台、胶囊分段器与 11 域实时状态灯矩阵，
/// 彻底取代原先拥挤的垂直下拉框（DropdownButton）列表。
class AiDefenseChannelsTab extends ConsumerWidget {
  const AiDefenseChannelsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final cfg = ref.watch(aiShieldConfigProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final cockpit = ref.watch(aiCockpitComputedProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final host = runtime.hostSnapshot;

    final channelDomains = cockpit.domains
        .where((d) => d.layer == 'channel')
        .toList();
    final isolationDomains = cockpit.domains
        .where((d) => d.layer == 'isolation')
        .toList();
    final envDomains = cockpit.domains
        .where((d) => d.layer == 'environment')
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Visual Fixed Node & Dedicated Port Stage (Zero Dropdowns!)
        MorewaterPanel(
          active: summary.enabled,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '固定海外专线与端口选型台',
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '锁定单一高净度海外节点与独立本地专口，节点异常时立即触发断线熔断，绝不退回本地网络。',
                          style: TextStyle(color: theme.soft, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      MorewaterStateCapsule(
                        key: const ValueKey('ai-emergency-kill-switch-btn'),
                        label: summary.emergencyKillSwitch
                            ? '解除断流锁死 · 恢复通道'
                            : '应急手动断流锁死测试',
                        tone: summary.emergencyKillSwitch
                            ? MorewaterCapsuleTone.warn
                            : MorewaterCapsuleTone.idle,
                        showIndicator: summary.emergencyKillSwitch,
                        busy: summary.isBusy,
                        onTap: summary.isBusy
                            ? null
                            : () {
                                if (summary.emergencyKillSwitch) {
                                  ctrl.disengageEmergencyKillSwitch(
                                    context: context,
                                  );
                                } else {
                                  ctrl.engageEmergencyKillSwitch(
                                    context: context,
                                  );
                                }
                              },
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.glow,
                          side: BorderSide(
                            color: theme.glow.withValues(alpha: 0.4),
                          ),
                        ),
                        onPressed: ctrl.copyAgentRepairPrompt,
                        child: const Text(
                          '复制给 Agent 诊断修复',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.ink,
                          side: BorderSide(color: theme.line),
                        ),
                        onPressed: ctrl.copyShellProxyEnv,
                        child: Text(
                          '复制专口命令 :${cfg.dedicatedPort}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final nodeCard = _buildVisualNodeCard(
                    context,
                    ref,
                    theme,
                    summary,
                  );
                  final portAndFailoverCard = _buildPortAndFailoverSelector(
                    context,
                    theme,
                    cfg,
                    ctrl,
                  );
                  if (constraints.maxWidth < 860) {
                    return Column(
                      children: [
                        nodeCard,
                        const SizedBox(height: 10),
                        portAndFailoverCard,
                      ],
                    );
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 11, child: nodeCard),
                        const SizedBox(width: 12),
                        Expanded(flex: 12, child: portAndFailoverCard),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 2. Three Data-Driven Defense Layer Cards (11-Domain Live State Machine)
        LayoutBuilder(
          builder: (context, constraints) {
            final l1 = _buildLayer1Card(
              context: context,
              theme: theme,
              layer: cockpit.defenseLayers[0],
              domains: channelDomains,
              cfg: cfg,
              hintsEnabled: runtime.showTechnicalHints,
              ctrl: ctrl,
            );
            final l2 = _buildLayer2Card(
              theme: theme,
              layer: cockpit.defenseLayers[1],
              domains: isolationDomains,
              host: host,
              isHostBusy: runtime.isHostBusy,
              hintsEnabled: runtime.showTechnicalHints,
              ctrl: ctrl,
            );
            final l3 = _buildLayer3Card(
              theme: theme,
              layer: cockpit.defenseLayers[2],
              domains: envDomains,
              host: host,
              isHostBusy: runtime.isHostBusy,
              hintsEnabled: runtime.showTechnicalHints,
              ctrl: ctrl,
            );
            if (constraints.maxWidth < 940) {
              return Column(
                children: [
                  l1,
                  const SizedBox(height: 12),
                  l2,
                  const SizedBox(height: 12),
                  l3,
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: l1),
                  const SizedBox(width: 12),
                  Expanded(child: l2),
                  const SizedBox(width: 12),
                  Expanded(child: l3),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildVisualNodeCard(
    BuildContext context,
    WidgetRef ref,
    MorewaterTheme theme,
    AiShieldLiveSummary summary,
  ) {
    final isBroken = summary.status == AiShieldChannelStatus.circuitBroken;
    final nodeName = summary.activeExitNode != null &&
            summary.activeExitNode != 'REJECT'
        ? summary.activeExitNode!
        : (summary.pinnedNode ?? '尚未选择代理（点此粘贴家宽或挑选）');
    final code = summary.exitCountry?.toUpperCase() ?? 'US';
    final purity = summary.purity;
    final customProxy = summary.activeCustomProxy;
    final ctrl = ref.read(aiShieldControllerProvider);
    final countries = ctrl.availableAiCountries();

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showAiNodePickerSheet(context, ref),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.background.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isBroken
                ? const Color(0xFFFF7A7A).withValues(alpha: 0.55)
                : theme.glow.withValues(alpha: 0.42),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: (isBroken ? const Color(0xFFFF7A7A) : theme.glow)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    code,
                    style: TextStyle(
                      color: isBroken ? const Color(0xFFFF7A7A) : theme.glow,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        customProxy != null
                            ? (customProxy.relayViaDailyProxy
                                  ? '当前锁定独立家宽/单节点（日常梯子前置中转）'
                                  : '当前锁定独立家宽/单节点（直连出口）')
                            : '当前锁定固定海外节点',
                        style: TextStyle(color: theme.muted, fontSize: 10.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        stripLeadingFlagEmoji(nodeName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isBroken
                        ? const Color(0xFFFF7A7A).withValues(alpha: 0.16)
                        : theme.panelActive,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: isBroken
                          ? const Color(0xFFFF7A7A).withValues(alpha: 0.45)
                          : theme.line,
                    ),
                  ),
                  child: Text(
                    isBroken ? '一键换新恢复' : '更换 / 导入代理',
                    style: TextStyle(
                      color: isBroken ? const Color(0xFFFF9B9B) : theme.glow,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _metaChip(
                  theme,
                  summary.exitDelay != null && summary.exitDelay! > 0
                      ? '延迟 ${summary.exitDelay} ms'
                      : '延迟待测',
                  theme.aqua,
                ),
                const SizedBox(width: 6),
                _metaChip(
                  theme,
                  purity?.score != null
                      ? '纯净度 ${purity!.tier.label} (${purity.score}分)'
                      : '纯净度待体检',
                  purity?.tier.isFailoverQualified == true
                      ? theme.aqua
                      : theme.soft,
                ),
                const SizedBox(width: 6),
                _metaChip(
                  theme,
                  summary.status == AiShieldChannelStatus.circuitBroken
                      ? '已熔断拦截'
                      : '防漏零回落',
                  summary.status == AiShieldChannelStatus.circuitBroken
                      ? const Color(0xFFFF7A7A)
                      : theme.soft,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '地区秒切：',
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                for (final item in countries.take(6))
                  InkWell(
                    borderRadius: BorderRadius.circular(7),
                    onTap: summary.isBusy
                        ? null
                        : () => ctrl.quickSwitchAiCountry(
                            item.countryCode,
                            context: context,
                          ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: code == item.countryCode
                            ? theme.glow.withValues(alpha: 0.2)
                            : theme.panelActive.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: code == item.countryCode
                              ? theme.glow.withValues(alpha: 0.6)
                              : theme.line,
                        ),
                      ),
                      child: Text(
                        item.count > 0
                            ? '${item.countryCode} ${item.label} (${item.count})'
                            : '${item.countryCode} ${item.label}',
                        style: TextStyle(
                          color: code == item.countryCode
                              ? theme.glow
                              : (item.count > 0 ? theme.ink : theme.muted),
                          fontSize: 10.5,
                          fontWeight: code == item.countryCode
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPortAndFailoverSelector(
    BuildContext context,
    MorewaterTheme theme,
    AiShieldConfig cfg,
    AiShieldController ctrl,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '本地独立专口端口（点击即切换，支持与外部代理无感并存）',
                style: TextStyle(color: theme.muted, fontSize: 10.5),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final p in const [27890, 27891, 27892]) ...[
                    if (p != 27890) const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => ctrl.updateShieldConfig(
                          (s) => s.copyWith(dedicatedPort: p),
                          context: context,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: cfg.dedicatedPort == p
                                ? theme.glow
                                : theme.panel,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: cfg.dedicatedPort == p
                                  ? theme.glow
                                  : theme.line,
                            ),
                          ),
                          child: Text(
                            p == 27890 ? ':$p 标准专口' : ':$p 并存专口',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: cfg.dedicatedPort == p
                                  ? const Color(0xFF041017)
                                  : theme.soft,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '单家宽防漂移容灾策略（永远锁定唯一出口 IP，禁止切备线或退回本地网络）',
                style: TextStyle(color: theme.muted, fontSize: 10.5),
              ),
              const SizedBox(height: 6),
              _segmentPill(
                theme: theme,
                active: true,
                label: '严格单点锁定（掉线即 REJECT 熔断 · 零 IP 漂移）',
                onTap: cfg.allowSameCountryFailover
                    ? () => ctrl.updateShieldConfig(
                        (s) => s.copyWith(allowSameCountryFailover: false),
                        context: context,
                      )
                    : () {},
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLayer1Card({
    required BuildContext context,
    required MorewaterTheme theme,
    required AiDefenseLayerSummary layer,
    required List<AiDomainStateItem> domains,
    required AiShieldConfig cfg,
    required bool hintsEnabled,
    required AiShieldController ctrl,
  }) {
    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _layerHeader(theme, '第一层 · 专属通道锁死', layer),
              const SizedBox(height: 4),
              Text(
                '把 AI 请求装入独立禁 UDP 专线，锁定认证同出口与精确上报阻断。',
                style: TextStyle(color: theme.muted, fontSize: 11),
              ),
              const SizedBox(height: 10),
              for (final d in domains) ...[
                _domainLedRow(theme, d, hintsEnabled),
                const SizedBox(height: 6),
              ],
              Divider(height: 16, color: theme.line),
              _compactSwitchRow(
                theme: theme,
                title: 'IP / DNS 泄露自动断网保护（异常即刻拉闸锁死）',
                value: cfg.strictFailClosed,
                onChanged: (v) => ctrl.updateShieldConfig(
                  (s) => s.copyWith(strictFailClosed: v),
                  context: context,
                ),
              ),
              _compactSwitchRow(
                theme: theme,
                title: '启用独立禁 UDP 专口监听',
                value: cfg.dedicatedIngressEnabled,
                onChanged: (v) => ctrl.updateShieldConfig(
                  (s) => s.copyWith(dedicatedIngressEnabled: v),
                  context: context,
                ),
              ),
              _compactSwitchRow(
                theme: theme,
                title: '浏览器登录域与专口同出口绑定',
                value: cfg.pinBrowserAuthDomains,
                onChanged: (v) => ctrl.updateShieldConfig(
                  (s) => s.copyWith(pinBrowserAuthDomains: v),
                  context: context,
                ),
              ),
              _compactSwitchRow(
                theme: theme,
                title: '精确静默拦截客户端遥测域名',
                value: cfg.blockAgentTelemetryDomains,
                onChanged: (v) => ctrl.updateShieldConfig(
                  (s) => s.copyWith(blockAgentTelemetryDomains: v),
                  context: context,
                ),
              ),
              _compactSwitchRow(
                theme: theme,
                title: '切换节点后自动复核纯净度',
                value: cfg.autoVerifyPurityOnSwitch,
                onChanged: (v) => ctrl.updateShieldConfig(
                  (s) => s.copyWith(autoVerifyPurityOnSwitch: v),
                  context: context,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLayer2Card({
    required MorewaterTheme theme,
    required AiDefenseLayerSummary layer,
    required List<AiDomainStateItem> domains,
    required AiHostProtectionSnapshot? host,
    required bool isHostBusy,
    required bool hintsEnabled,
    required AiShieldController ctrl,
  }) {
    final sandboxOn = host?.sandboxEnabled ?? true;
    final allowLocal = host?.sandboxAllowLocalhostDev ?? true;
    final takeoverOn = host?.desktopTakeoverActive ?? false;

    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _layerHeader(theme, '第二层 · 应用防越狱隔离', layer),
              const SizedBox(height: 4),
              Text(
                '命令行套上 Seatbelt 内核围栏，桌面端启用程序坞单图标无感守护。',
                style: TextStyle(color: theme.muted, fontSize: 11),
              ),
              const SizedBox(height: 10),
              for (final d in domains) ...[
                _domainLedRow(theme, d, hintsEnabled),
                const SizedBox(height: 6),
              ],
              if (Platform.isMacOS) ...[
                Divider(height: 16, color: theme.line),
                _compactSwitchRow(
                  theme: theme,
                  title: '启用命令行 Seatbelt 内核沙盒',
                  value: sandboxOn,
                  onChanged: isHostBusy
                      ? null
                      : (v) => ctrl.syncHostSandbox(enable: v),
                ),
                _compactSwitchRow(
                  theme: theme,
                  title: '沙盒放行本机 localhost 开发调试',
                  value: allowLocal,
                  onChanged: isHostBusy
                      ? null
                      : (v) => ctrl.syncHostSandbox(allowLocalhostDev: v),
                ),
                _compactSwitchRow(
                  theme: theme,
                  title: '程序坞单图标无感启动守护',
                  value: takeoverOn,
                  onChanged: isHostBusy ? null : ctrl.toggleDesktopTakeover,
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (Platform.isMacOS) ...[
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.glow,
                      foregroundColor: const Color(0xFF041017),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                    ),
                    onPressed: isHostBusy ? null : () => ctrl.syncHostSandbox(),
                    child: Text(
                      isHostBusy ? '正在同步…' : '同步命令行沙盒与 PATH',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.ink,
                    side: BorderSide(color: theme.line),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                  ),
                  onPressed: isHostBusy
                      ? null
                      : ((host?.shellClobberCount ?? 0) > 0
                            ? ctrl.fixHostShellClobber
                            : ctrl.copyAgentRepairPrompt),
                  child: Text(
                    (host?.shellClobberCount ?? 0) > 0
                        ? '修复终端冲突'
                        : '复制给 Agent 修复',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLayer3Card({
    required MorewaterTheme theme,
    required AiDefenseLayerSummary layer,
    required List<AiDomainStateItem> domains,
    required AiHostProtectionSnapshot? host,
    required bool isHostBusy,
    required bool hintsEnabled,
    required AiShieldController ctrl,
  }) {
    final ipv6List = host?.hardwareIpv6 ?? const <AiHardwareIpv6Entry>[];
    final hasIpv6On = (host?.ipv6EnabledCount ?? 0) > 0;
    final canMutateHostOs = Platform.isMacOS || Platform.isWindows;
    final currentTz = normalizeHostTimeZoneId(host?.timeZoneId ?? '');
    final autoTzActive = host?.autoTimeZoneActive;

    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _layerHeader(theme, '第三层 · 硬件与环境纯净', layer),
              const SizedBox(height: 4),
              Text(
                '复用首次系统授权（无需二次输密码）一键关闭自动时区、秒切美/日/新/英时区并封堵网卡 IPv6。',
                style: TextStyle(color: theme.muted, fontSize: 11),
              ),
              const SizedBox(height: 10),
              for (final d in domains) ...[
                _domainLedRow(theme, d, hintsEnabled),
                const SizedBox(height: 6),
              ],
              if (canMutateHostOs) ...[
                Divider(height: 14, color: theme.line),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        autoTzActive == true
                            ? '系统自动时区：未关（Wi-Fi 定位可能切回国内）'
                            : '系统时区快捷锁定（自动关闭系统自动时区）',
                        style: TextStyle(
                          color: autoTzActive == true ? theme.sand : theme.soft,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (autoTzActive == true &&
                        isCompliantOverseasTimeZone(currentTz))
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: isHostBusy
                            ? null
                            : () => ctrl.setHostTimeZone(
                                currentTz,
                                disableAuto: true,
                              ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            '仅锁死当前 ›',
                            style: TextStyle(
                              color: theme.glow,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final preset in kAiTimeZonePresets)
                      InkWell(
                        borderRadius: BorderRadius.circular(7),
                        onTap: isHostBusy
                            ? null
                            : () => ctrl.setHostTimeZone(
                                preset.timeZoneId,
                                disableAuto: !preset.isRestoreDomestic,
                              ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: currentTz == preset.timeZoneId &&
                                    autoTzActive != true
                                ? theme.aqua.withValues(alpha: 0.18)
                                : theme.background.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: currentTz == preset.timeZoneId &&
                                      autoTzActive != true
                                  ? theme.aqua.withValues(alpha: 0.55)
                                  : theme.line,
                            ),
                          ),
                          child: Text(
                            preset.shortLabel,
                            style: TextStyle(
                              color: currentTz == preset.timeZoneId &&
                                      autoTzActive != true
                                  ? theme.aqua
                                  : (preset.isRestoreDomestic
                                        ? theme.muted
                                        : theme.ink),
                              fontSize: 10.5,
                              fontWeight: currentTz == preset.timeZoneId
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (ipv6List.isNotEmpty) ...[
                Divider(height: 16, color: theme.line),
                Text(
                  '物理网卡双栈实测明细',
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                for (final nic in ipv6List) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      children: [
                        Text(
                          '${nic.name} (${nic.device})',
                          style: TextStyle(color: theme.soft, fontSize: 11),
                        ),
                        const Spacer(),
                        Text(
                          nic.enabled ? '公网 IPv6 开启' : '无公网 IPv6',
                          style: TextStyle(
                            color: nic.enabled ? theme.sand : theme.aqua,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.ink,
                    side: BorderSide(color: theme.line),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                  ),
                  onPressed: (!canMutateHostOs || isHostBusy || !hasIpv6On)
                      ? null
                      : ctrl.disableHostIpv6,
                  child: const Text(
                    '一键关闭 IPv6',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              if (Platform.isMacOS) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                    ),
                    onPressed: ctrl.openMacosNetworkSettings,
                    child: const Text(
                      '系统网络设置',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _layerHeader(
    MorewaterTheme theme,
    String title,
    AiDefenseLayerSummary layer,
  ) {
    final isAlert = layer.severity == 'bad' || layer.severity == 'warn';
    final c = layer.severity == 'bad'
        ? const Color(0xFFEE8A82)
        : (layer.severity == 'warn' ? theme.sand : theme.soft);
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: theme.ink,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Text(
          '${layer.passed}/${layer.total} 达标',
          style: TextStyle(
            color: isAlert ? c : theme.muted,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _domainLedRow(
    MorewaterTheme theme,
    AiDomainStateItem d,
    bool hintsEnabled,
  ) {
    final c = d.severity == 'bad'
        ? const Color(0xFFFF7A7A)
        : (d.severity == 'warn'
              ? theme.sand
              : (d.severity == 'ok' ? theme.aqua : theme.soft));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        children: [
          Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: AiPlainTermLabel(
              text: d.title,
              technicalHint: '${d.summary}（${d.technicalHint}）',
              hintsEnabled: hintsEnabled,
              style: TextStyle(
                color: theme.ink,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            d.phaseLabel,
            style: TextStyle(
              color: c,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _compactSwitchRow({
    required MorewaterTheme theme,
    required String title,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(color: theme.soft, fontSize: 11.5),
            ),
          ),
          Transform.scale(
            scale: 0.82,
            child: Switch.adaptive(
              value: value,
              activeThumbColor: theme.glow,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmentPill({
    required MorewaterTheme theme,
    required bool active,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
        decoration: BoxDecoration(
          color: active ? theme.panelActive : theme.panel,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active ? theme.glow : theme.line,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: active ? theme.glow : theme.soft,
            fontSize: 11,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _metaChip(MorewaterTheme theme, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
