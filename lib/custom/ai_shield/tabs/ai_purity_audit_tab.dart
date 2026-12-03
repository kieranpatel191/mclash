import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_telemetry_charts.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 「纯净度与 IP 体检」子页签：100% 完整保全原版 12 项全链路体检、
/// 6 维出口 IP 纯净度/住宅/机房/VPN/Tor/WARP 透视、6 大 AI 域同出口矩阵、
/// 4 项内核沙盒主动防漏探针、8 项 100 权重本机环境归因与浏览器 WebRTC 防漏指南（零明文 IP）。
class AiPurityAuditTab extends ConsumerStatefulWidget {
  const AiPurityAuditTab({super.key});

  @override
  ConsumerState<AiPurityAuditTab> createState() => _AiPurityAuditTabState();
}

class _AiPurityAuditTabState extends ConsumerState<AiPurityAuditTab> {
  bool _showPassedSignals = false;
  bool _browserGuideExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final cfg = ref.watch(aiShieldConfigProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final cockpit = ref.watch(aiCockpitComputedProvider);
    final ctrl = ref.read(aiShieldControllerProvider);

    final report = runtime.latestReport;
    final purity = report?.purity ?? summary.purity ?? AiPuritySummary.pending;
    final checks = report?.domainChecks ??
        [
          for (final d in kAiShieldAuditedDomains)
            AiDomainCheck(
              domain: d.domain,
              purpose: d.purpose,
              detail: summary.enabled
                  ? '点击上方「开始 12 项全链路体检」并发实测该域'
                  : '开启 AI 护航专口后可并发核验同出口一致性',
            ),
        ];

    final issueSignals =
        cockpit.localRiskSignals.where((s) => s.penalty > 0).toList()
          ..sort((a, b) => b.penalty.compareTo(a.penalty));
    final passedSignals = cockpit.localRiskSignals
        .where((s) => s.penalty == 0)
        .toList();
    final topTwo = issueSignals.take(2).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Top 12-Item Active Audit Command Deck + Progress Bar + Top-2 Priority Fixes
        MorewaterPanel(
          active: summary.isAuditing,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, deckConstraints) {
                  final titleBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '12 项全链路纯净度与 IP 风控体检中心',
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          _pill(
                            theme: theme,
                            label: '零明文 IP 留存',
                            color: theme.aqua,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '一次并发完成「6 大核心 AI 域同出口核验 + 出口住宅/机房/VPN/黑名单匿名属性透视 + 4 项内核沙盒实测 + 100 权重本机环境归因」。',
                        style: TextStyle(
                          color: theme.soft,
                          fontSize: 11.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  );
                  final copyBtn = OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                    ),
                    onPressed: report == null
                        ? null
                        : ctrl.copyRedactedAuditReport,
                    child: const Text(
                      '复制脱敏体检报告',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                  final runBtn = FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.glow,
                      foregroundColor: const Color(0xFF041017),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                    ),
                    onPressed: summary.isAuditing
                        ? null
                        : () async {
                            if (!summary.enabled) {
                              final ok = await ctrl.enableAiShield(
                                context: context,
                              );
                              if (!ok) return;
                            }
                            await ctrl.runAuditAndEnforceGate();
                          },
                    child: Text(
                      summary.isAuditing
                          ? '正在执行 12 项体检…'
                          : (summary.enabled
                                ? '开始 12 项全链路体检'
                                : '一键开启并运行体检'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                  final replaceBtn = OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.glow,
                      side: BorderSide(color: theme.line),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 11,
                      ),
                    ),
                    onPressed: () => showAiNodePickerSheet(context, ref),
                    child: const Text(
                      '更换 / 导入代理',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                  if (deckConstraints.maxWidth < 760) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleBlock,
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [replaceBtn, copyBtn, runBtn],
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: titleBlock),
                      const SizedBox(width: 12),
                      replaceBtn,
                      const SizedBox(width: 8),
                      copyBtn,
                      const SizedBox(width: 8),
                      runBtn,
                    ],
                  );
                },
              ),
              if (summary.isAuditing) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: runtime.auditProgress,
                    minHeight: 6,
                    backgroundColor: theme.line,
                    valueColor: AlwaysStoppedAnimation<Color>(theme.glow),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  runtime.auditStepLabel ?? '正在经本地专口探测并执行内存一致性比对…',
                  style: TextStyle(color: theme.glow, fontSize: 11),
                ),
              ],
              const SizedBox(height: 12),
              // Privacy Switch for External Anonymous IP Attribute Query
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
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
                            '体检时经专口匿名核验出口线路性质（住宅宽带 / 商业 ISP / 机房托管 / 风险黑名单）',
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '仅提取非身份分类布尔标记计算净度分，函数返回前立即丢弃响应体，绝不记录 IP、ASN、城市或运营商名称。',
                            style: TextStyle(color: theme.muted, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: cfg.allowAnonymousPurityCheck,
                      activeThumbColor: theme.glow,
                      onChanged: (val) => ctrl.updateShieldConfig(
                        (s) => s.copyWith(allowAnonymousPurityCheck: val),
                        context: context,
                      ),
                    ),
                  ],
                ),
              ),
              if (topTwo.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.sand.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.sand.withValues(alpha: 0.36),
                    ),
                  ),
                  child: Row(
                    children: [
                      MorewaterPulseDot(color: theme.sand, size: 8),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '最高权重优先优化建议：${topTwo.map((s) => '${s.title}（-${s.penalty}分 · ${s.observedValue}）').join('  ｜  ')}',
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (topTwo.first.fixCommand != null)
                        TextButton(
                          onPressed: () => _runSignalFix(
                            context,
                            ctrl,
                            topTwo.first.fixCommand!,
                          ),
                          child: Text(
                            topTwo.first.fixLabel ?? '立即修复',
                            style: TextStyle(
                              color: theme.glow,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 2. Row 2: 6-Domain Same-Exit Consistency Matrix (Left) + Exit IP Purity & 6-Attr Breakdown (Right)
        LayoutBuilder(
          builder: (context, constraints) {
            final domainCard = _buildSixDomainMatrixCard(
              theme: theme,
              checks: checks,
              report: report,
              hintsEnabled: runtime.showTechnicalHints,
            );
            final purityCard = _buildExitPurityBreakdownCard(
              theme: theme,
              purity: purity,
              sockets: cockpit.sockets,
            );
            if (constraints.maxWidth < 880) {
              return Column(
                children: [
                  purityCard,
                  const SizedBox(height: 12),
                  domainCard,
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 12, child: domainCard),
                  const SizedBox(width: 12),
                  Expanded(flex: 10, child: purityCard),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        // 3. Row 3: 4-Item Kernel Sandbox Active Leak Probes
        _buildSandboxProbesCard(
          theme: theme,
          sandbox: runtime.sandboxAudit,
          host: runtime.hostSnapshot,
          isHostBusy: runtime.isHostBusy,
          onSyncAndAudit: () => ctrl.syncHostSandbox(),
        ),
        const SizedBox(height: 12),
        // 4. Row 4: 8-Signal 100-Weight Local Environment Risk Attribution
        _buildWeightedLocalSignalsCard(
          context: context,
          theme: theme,
          cockpit: cockpit,
          issueSignals: issueSignals,
          passedSignals: passedSignals,
          hintsEnabled: runtime.showTechnicalHints,
          ctrl: ctrl,
        ),
        const SizedBox(height: 12),
        // 5. Row 5: Browser WebRTC Non-Destructive Guidance & External Verification
        _buildBrowserGuidanceCard(theme: theme, ctrl: ctrl),
      ],
    );
  }

  Widget _buildSixDomainMatrixCard({
    required MorewaterTheme theme,
    required List<AiDomainCheck> checks,
    required AiShieldAuditReport? report,
    required bool hintsEnabled,
  }) {
    final okCount = report?.consistentDomainCount ?? 0;
    final allOk = report?.allDomainsConsistent == true;

    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AiPlainTermLabel(
                      text: '6 大核心 AI 域同出口一致性矩阵',
                      technicalHint:
                          '经本地专口并发访问 6 大域 /cdn-cgi/trace，在局部栈内存中比对出口 IP 是否完全同一（识别机场轮换池）',
                      hintsEnabled: hintsEnabled,
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '确保对话 API、网页端、开发者台、OAuth 登录与人机验证走同一个海外出口',
                      style: TextStyle(color: theme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              _pill(
                theme: theme,
                label: report == null
                    ? '待实测'
                    : '$okCount/${checks.length} 同出口',
                color: report == null
                    ? theme.muted
                    : (allOk ? theme.aqua : theme.sand),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < checks.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            _domainRow(theme, checks[i]),
          ],
        ],
      ),
    );
  }

  Widget _domainRow(MorewaterTheme theme, AiDomainCheck item) {
    final bool? ok = item.consistentWithDedicated;
    final supported = item.supportedRegion != false;
    final Color statusColor = (ok == false || !supported)
        ? const Color(0xFFFF7A7A)
        : (ok == true ? theme.aqua : theme.muted);
    final badgeText = !supported
        ? '受限地区'
        : (ok == true ? '同出口 ✓' : (ok == false ? '多出口漂移' : '待实测'));
    final locText = item.country == null
        ? '未探测'
        : '${item.country!.toUpperCase()}${item.colo != null ? ' · ${item.colo}' : ''}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: ok == false
              ? const Color(0xFFFF7A7A).withValues(alpha: 0.45)
              : theme.line,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.domain,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      item.purpose,
                      style: TextStyle(color: theme.muted, fontSize: 10.5),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  item.detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.soft, fontSize: 10.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$locText${item.latencyMs != null ? ' · ${item.latencyMs}ms' : ''}',
                style: TextStyle(
                  color: theme.soft,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                badgeText,
                style: TextStyle(
                  color: statusColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExitPurityBreakdownCard({
    required MorewaterTheme theme,
    required AiPuritySummary purity,
    required AiHostSocketSummary sockets,
  }) {
    final scoreColor = purity.score == null
        ? theme.muted
        : (purity.tier.isFailoverQualified ? theme.aqua : theme.sand);
    final splitIsolated = sockets.everyday == 0;

    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '出口 IP 纯净度与匿名属性透视',
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          purity.sourceNote,
                          style: TextStyle(color: theme.muted, fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        purity.score != null ? '${purity.score} 分' : '待检',
                        style: TextStyle(
                          color: scoreColor,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        '档位 ${purity.tier.label}',
                        style: TextStyle(
                          color: theme.soft,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AiPuritySpectrumBar(activeTier: purity.tier),
              const SizedBox(height: 12),
              // 6-Cell Exit IP Categorical Risk Breakdown
              Row(
                children: [
                  Expanded(
                    child: _purityAttrCell(
                      theme: theme,
                      title: '线路性质（ISP / IDC）',
                      value: purity.lineTypeLabel,
                      color: purity.datacenterFlag == false
                          ? theme.aqua
                          : (purity.datacenterFlag == true
                                ? theme.sand
                                : theme.ink),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _purityAttrCell(
                      theme: theme,
                      title: '官方支持地区校验',
                      value: purity.regionLabel,
                      color: purity.supportedRegion == false
                          ? const Color(0xFFFF7A7A)
                          : (purity.supportedRegion == true
                                ? theme.aqua
                                : theme.soft),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _purityAttrCell(
                      theme: theme,
                      title: '商业 VPN / 公共代理特征',
                      value: purity.vpnOrProxyFlag == null
                          ? '待体检'
                          : (purity.vpnOrProxyFlag! ? '命中代理特征' : '未命中（低风控）'),
                      color: purity.vpnOrProxyFlag == null
                          ? theme.muted
                          : (purity.vpnOrProxyFlag! ? theme.sand : theme.aqua),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _purityAttrCell(
                      theme: theme,
                      title: 'Tor / 滥用黑名单记录',
                      value: purity.torOrAbuseFlag == null
                          ? '待体检'
                          : (purity.torOrAbuseFlag! ? '存在异常记录' : '0 条不良记录'),
                      color: purity.torOrAbuseFlag == null
                          ? theme.muted
                          : (purity.torOrAbuseFlag!
                                ? const Color(0xFFFF7A7A)
                                : theme.aqua),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _purityAttrCell(
                      theme: theme,
                      title: 'WARP / 私密中继嵌套',
                      value: purity.warpClean == null
                          ? '待体检'
                          : (purity.warpClean! ? '未嵌套（纯净）' : '检测到嵌套'),
                      color: purity.warpClean == null
                          ? theme.muted
                          : (purity.warpClean! ? theme.aqua : theme.sand),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _purityAttrCell(
                      theme: theme,
                      title: '日常分流串线隔离',
                      value: splitIsolated
                          ? '仅专口通信 · 正常'
                          : '发现 ${sockets.everyday} 条串线',
                      color: splitIsolated ? theme.aqua : theme.sand,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '选线建议：B 级（68 分）及以上且 6/6 同出口的节点适合长期绑定 AI 账号；若提示多出口轮换，建议换单节点专线。',
            style: TextStyle(color: theme.muted, fontSize: 10.5, height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _purityAttrCell({
    required MorewaterTheme theme,
    required String title,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.52),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: theme.muted, fontSize: 10)),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSandboxProbesCard({
    required MorewaterTheme theme,
    required AiSandboxAuditSnapshot? sandbox,
    required AiHostProtectionSnapshot? host,
    required bool isHostBusy,
    required VoidCallback onSyncAndAudit,
  }) {
    final checks = sandbox?.checks ??
        const [
          AiSandboxCheckItem(
            id: 'sandboxDirectIP',
            title: '防外网直连偷跑',
            state: 'warn',
            headline: '待同步实测',
            detail: '内核层拦截绕过专口的公网 IP 直连请求。',
          ),
          AiSandboxCheckItem(
            id: 'sandboxDNSBlock',
            title: '防本机 DNS 泄露',
            state: 'warn',
            headline: '待同步实测',
            detail: '封锁本机 mDNSResponder，确保域名仅在远端解析。',
          ),
          AiSandboxCheckItem(
            id: 'sandboxCrossPort',
            title: '防串入日常代理口',
            state: 'warn',
            headline: '待同步实测',
            detail: '阻止受护命令行误连日常代理端口。',
          ),
          AiSandboxCheckItem(
            id: 'sandboxLoopbackDev',
            title: '本地开发与专口回环',
            state: 'warn',
            headline: '待同步实测',
            detail: '放行 localhost 本地调试端口与 AI 专口。',
          ),
        ];

    return MorewaterPanel(
      deep: true,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Platform.isMacOS
                          ? '内核网络沙盒 4 项主动防漏探针（macOS Seatbelt）'
                          : '终端专口与虚拟网卡隔离说明（Seatbelt 内核沙盒仅适用于 macOS）',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      !Platform.isMacOS
                          ? '当前系统通过 127.0.0.1 独立禁 UDP 专口、加密 DoH 解析与深度代理虚拟网卡完成防漏隔离。'
                          : (sandbox?.summary ??
                                (host?.sandboxInstalled == true
                                    ? '内核沙盒已安装，点击体检或右侧按钮可执行实时拦截演练'
                                    : '一键同步后将在系统内核层为 claude / codex / agy 建立防泄漏围栏')),
                      style: TextStyle(color: theme.soft, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (Platform.isMacOS)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.ink,
                    side: BorderSide(color: theme.line),
                  ),
                  onPressed: isHostBusy ? null : onSyncAndAudit,
                  child: Text(
                    isHostBusy ? '正在同步实测…' : '同步并实测内核沙盒',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (Platform.isMacOS) ...[
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, sbConstraints) {
                final cardList = <Widget>[
                  for (var i = 0; i < checks.length; i++)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.background.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: theme.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 6.5,
                                height: 6.5,
                                decoration: BoxDecoration(
                                  color: checks[i].state == 'pass'
                                      ? theme.aqua
                                      : (checks[i].state == 'fail'
                                            ? const Color(0xFFFF7A7A)
                                            : theme.sand),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  checks[i].title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.ink,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            checks[i].headline,
                            style: TextStyle(
                              color: checks[i].state == 'pass'
                                  ? theme.aqua
                                  : theme.sand,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            checks[i].detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.muted,
                              fontSize: 10,
                              height: 1.32,
                            ),
                          ),
                        ],
                      ),
                    ),
                ];
                if (sbConstraints.maxWidth < 680) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < cardList.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        cardList[i],
                      ],
                    ],
                  );
                }
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < cardList.length; i++) ...[
                        if (i > 0) const SizedBox(width: 9),
                        Expanded(child: cardList[i]),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWeightedLocalSignalsCard({
    required BuildContext context,
    required MorewaterTheme theme,
    required AiCockpitComputedState cockpit,
    required List<AiLocalRiskSignal> issueSignals,
    required List<AiLocalRiskSignal> passedSignals,
    required bool hintsEnabled,
    required AiShieldController ctrl,
  }) {
    final penaltyColor = cockpit.localRiskPenalty == 0
        ? theme.aqua
        : (cockpit.localRiskPenalty >= 36
              ? const Color(0xFFFF7A7A)
              : theme.sand);

    return MorewaterPanel(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '本机环境安全归因（满分 100 权重扣分模型）',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '待留意的扣分项自动置顶展示，已通过的满分安全项默认收起，减少视觉噪音。',
                      style: TextStyle(color: theme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              _pill(
                theme: theme,
                label: cockpit.localRiskPenalty == 0
                    ? '0 扣分 · 极低风险'
                    : '-${cockpit.localRiskPenalty} 分 · ${cockpit.localRiskGrade}',
                color: penaltyColor,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (issueSignals.isEmpty)
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: theme.aqua.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.aqua.withValues(alpha: 0.35)),
              ),
              child: Text(
                '全部 8 项本机环境安全信号均已达标（0 扣分）。',
                style: TextStyle(
                  color: theme.aqua,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final sig in issueSignals)
                  SizedBox(
                    width: 390,
                    child: _signalTile(
                      context: context,
                      theme: theme,
                      sig: sig,
                      hintsEnabled: hintsEnabled,
                      ctrl: ctrl,
                    ),
                  ),
              ],
            ),
          if (passedSignals.isNotEmpty) ...[
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () =>
                  setState(() => _showPassedSignals = !_showPassedSignals),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      _showPassedSignals
                          ? Icons.keyboard_arrow_down_rounded
                          : Icons.keyboard_arrow_right_rounded,
                      size: 16,
                      color: theme.aqua,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '查看已达标的 ${passedSignals.length} 项本机安全检查（+0 扣分）',
                      style: TextStyle(
                        color: theme.soft,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showPassedSignals) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final sig in passedSignals)
                    SizedBox(
                      width: 390,
                      child: _signalTile(
                        context: context,
                        theme: theme,
                        sig: sig,
                        hintsEnabled: hintsEnabled,
                        ctrl: ctrl,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _signalTile({
    required BuildContext context,
    required MorewaterTheme theme,
    required AiLocalRiskSignal sig,
    required bool hintsEnabled,
    required AiShieldController ctrl,
  }) {
    final c = sig.penalty == 0
        ? theme.aqua
        : (sig.severity == 'bad' ? const Color(0xFFFF7A7A) : theme.sand);

    final tile = Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.52),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: sig.penalty > 0 ? c.withValues(alpha: 0.42) : theme.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  sig.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.glow.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  sig.visibilityLabel,
                  style: TextStyle(
                    color: theme.glow,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                sig.penalty == 0 ? '+0 正常' : '-${sig.penalty}/${sig.weight}',
                style: TextStyle(
                  color: c,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '实测：${sig.observedValue}（权重 ${sig.weight}/100）',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sig.detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: theme.soft, fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              if (sig.fixCommand != null) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.glow,
                    side: BorderSide(color: theme.glow.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      _runSignalFix(context, ctrl, sig.fixCommand!),
                  child: Text(
                    sig.fixLabel ?? '修复',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    if (!hintsEnabled) return tile;
    return Tooltip(
      message:
          '权重 ${sig.weight}/100 · 可见范围：${sig.visibilityLabel} · 当前值：${sig.observedValue}',
      child: tile,
    );
  }

  Widget _buildBrowserGuidanceCard({
    required MorewaterTheme theme,
    required AiShieldController ctrl,
  }) {
    return MorewaterPanel(
      deep: true,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(
              () => _browserGuideExpanded = !_browserGuideExpanded,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.language_rounded,
                  size: 16,
                  color: theme.glow,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '浏览器 WebRTC 非破坏性防泄漏指南与外部第三方复核入口',
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  _browserGuideExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: theme.soft,
                ),
              ],
            ),
          ),
          if (_browserGuideExpanded) ...[
            const SizedBox(height: 10),
            Text(
              '浏览器内部的 WebRTC / Canvas / WebGL 属于 Chrome 进程内部特征。建议在浏览器隐私扩展中开启非破坏性的 '
              '`disable_non_proxied_udp`（保留正常音视频通话，仅拦截未走代理的 UDP 泄露），切勿粗暴篡改浏览器指纹导致人机校验死循环。',
              style: TextStyle(
                color: theme.soft,
                fontSize: 11.5,
                height: 1.42,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.ink,
                    side: BorderSide(color: theme.line),
                  ),
                  onPressed: () =>
                      ctrl.openExternalUrl('https://ip.cx/claude'),
                  child: const Text(
                    '在浏览器打开 ip.cx/claude 复核',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.ink,
                    side: BorderSide(color: theme.line),
                  ),
                  onPressed: () =>
                      ctrl.openExternalUrl('https://cleanip.io/claude'),
                  child: const Text(
                    '在浏览器打开 cleanip.io/claude 复核',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _runSignalFix(
    BuildContext context,
    AiShieldController ctrl,
    String cmd,
  ) async {
    switch (cmd) {
      case 'disable-ipv6':
        await ctrl.disableHostIpv6();
        break;
      case 'sandbox-sync':
        await ctrl.syncHostSandbox();
        break;
      case 'enable-shield':
        await ctrl.enableAiShield(context: context);
        break;
    }
  }

  Widget _pill({
    required MorewaterTheme theme,
    required String label,
    required Color color,
  }) {
    final isAlert =
        color == theme.sand || color.toARGB32() == const Color(0xFFFF7A7A).toARGB32();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: ShapeDecoration(
        color: isAlert ? color.withValues(alpha: 0.10) : theme.panelDeep,
        shape: StadiumBorder(
          side: BorderSide(
            color: isAlert ? color.withValues(alpha: 0.34) : theme.line,
          ),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: isAlert ? color : theme.soft,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
