import 'dart:ui' as ui;

import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 新手 1 → 2 → 3 渐进上手引导横栏（完成后或点击 × 可收起，可在 30 秒指南重新打开）。
class AiBeginnerOnboardingRail extends StatelessWidget {
  final List<AiOnboardingStep> steps;
  final bool hintsEnabled;
  final ValueChanged<String> onAction;
  final VoidCallback onOpenGuide;
  final VoidCallback onDismiss;

  const AiBeginnerOnboardingRail({
    super.key,
    required this.steps,
    required this.hintsEnabled,
    required this.onAction,
    required this.onOpenGuide,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final doneCount = steps.where((s) => s.completed).length;

    return MorewaterPanel(
      active: true,
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MorewaterShieldGlyph(size: 18, color: theme.aqua, active: true),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  doneCount >= steps.length
                      ? '全部 3 步核心护航已点亮，可收起引导'
                      : '新手三步上手 · 按 1 → 2 → 3 点亮完整 AI 防漏保护（日常上网完全不受影响）',
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.aqua.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '进度 $doneCount/${steps.length}',
                  style: TextStyle(
                    color: theme.aqua,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: onOpenGuide,
                style: TextButton.styleFrom(
                  foregroundColor: theme.glow,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('30 秒图解', style: TextStyle(fontSize: 11.5)),
              ),
              IconButton(
                onPressed: onDismiss,
                icon: Icon(Icons.close_rounded, size: 15, color: theme.muted),
                tooltip: '收起新手引导',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, stepConstraints) {
              if (stepConstraints.maxWidth < 620) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      _buildStepCard(theme, steps[i]),
                    ],
                  ],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: _buildStepCard(theme, steps[i])),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildStepCard(MorewaterTheme theme, AiOnboardingStep step) {
    final border = step.isCurrent
        ? theme.glow.withValues(alpha: 0.58)
        : (step.completed ? theme.aqua.withValues(alpha: 0.36) : theme.line);
    final card = Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.52),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 19,
                    height: 19,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: step.completed
                          ? theme.aqua
                          : (step.isCurrent ? theme.glow : theme.line),
                      shape: BoxShape.circle,
                    ),
                    child: step.completed
                        ? const Icon(
                            Icons.check_rounded,
                            size: 12,
                            color: Color(0xFF041017),
                          )
                        : Text(
                            '${step.number}',
                            style: TextStyle(
                              color: step.isCurrent
                                  ? const Color(0xFF041017)
                                  : theme.soft,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      step.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                step.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.soft,
                  fontSize: 10.5,
                  height: 1.35,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (step.completed)
            Text(
              '已就绪',
              style: TextStyle(
                color: theme.aqua,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            )
          else
            SizedBox(
              height: 28,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: step.isCurrent ? theme.glow : theme.panel,
                  foregroundColor: step.isCurrent
                      ? const Color(0xFF041017)
                      : theme.ink,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  textStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => onAction(step.actionKey),
                child: Text(step.actionLabel),
              ),
            ),
        ],
      ),
    );

    if (hintsEnabled && step.technicalHint.isNotEmpty) {
      return Tooltip(message: step.technicalHint, child: card);
    }
    return card;
  }
}

/// 根因折叠诊断横幅（把连带症状折叠为唯一根因与一键修复按钮，消除满屏红字恐慌）。
class AiRootCauseBanner extends StatelessWidget {
  final AiRootCauseDiagnosis diagnosis;
  final bool isBusy;
  final ValueChanged<String> onAction;

  const AiRootCauseBanner({
    super.key,
    required this.diagnosis,
    required this.isBusy,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final hasBad = diagnosis.primaryCauses.any((c) => c.severity == 'bad');
    final accent = diagnosis.isAllClear
        ? theme.aqua
        : (hasBad ? const Color(0xFFFF7A7A) : theme.sand);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.38)),
      ),
      child: Row(
        children: [
          MorewaterPulseDot(
            color: accent,
            pulsing: !diagnosis.isAllClear,
            size: 9,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  diagnosis.headline,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  diagnosis.explanation,
                  style: TextStyle(
                    color: theme.soft,
                    fontSize: 11.5,
                    height: 1.38,
                  ),
                ),
                if (diagnosis.healthyBaselines.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    '已确认正常基线：${diagnosis.healthyBaselines.join(' · ')}',
                    style: TextStyle(color: theme.muted, fontSize: 10.5),
                  ),
                ],
              ],
            ),
          ),
          if (diagnosis.primaryActionKey != null &&
              diagnosis.primaryActionLabel != null) ...[
            const SizedBox(width: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: diagnosis.isAllClear
                    ? theme.panelActive
                    : accent,
                foregroundColor: diagnosis.isAllClear
                    ? theme.aqua
                    : const Color(0xFF041017),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
              onPressed: isBusy
                  ? null
                  : () => onAction(diagnosis.primaryActionKey!),
              child: Text(
                diagnosis.primaryActionLabel!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 30 秒新手图解与大白话 ↔ 专业术语对照侧栏抽屉。
class AiQuickGuideDrawer extends StatelessWidget {
  final bool showTechnicalHints;
  final bool onboardingDismissed;
  final ValueChanged<bool> onToggleHints;
  final VoidCallback onRestoreOnboarding;
  final VoidCallback onClose;

  const AiQuickGuideDrawer({
    super.key,
    required this.showTechnicalHints,
    required this.onboardingDismissed,
    required this.onToggleHints,
    required this.onRestoreOnboarding,
    required this.onClose,
  });

  static const _glossary = <({String plain, String tech, String why})>[
    (
      plain: 'AI 专属安全通道',
      tech: '127.0.0.1:27890 (禁 UDP + 子规则)',
      why: '专门给 AI 工具走固定海外专线，节点故障立刻停发拦截，绝不偷偷退回国内网络。',
    ),
    (
      plain: '日常上网通道',
      tech: '常规混合监听端口（规则分流）',
      why: '微信、国内网站、网银继续按原速直连，与 AI 专线完全分开、互不干扰。',
    ),
    (
      plain: '纯净度与匿名属性体检',
      tech: '6 域同出口 + 住宅/机房/WARP 布尔透视',
      why: '仅在内存比对出口一致性与线路性质（原生住宅 ISP 更不易触发验证），全程零明文 IP 留存。',
    ),
    (
      plain: '命令行防绕路围栏',
      tech: 'macOS Seatbelt (.sb) 内核网络沙盒',
      why: '在系统内核层禁止终端 CLI 绕过专口直连外网、本机解析域名或误连日常代理端口。',
    ),
    (
      plain: '子进程代理防覆盖',
      tech: '\${HTTP_PROXY:-...} 环境变量守卫',
      why: '防止 ~/.zshrc 写死日常端口，避免 Codex / IDE 拉起后台子进程时冲掉 AI 专口。',
    ),
    (
      plain: '四层隐私遥测静默',
      tech: '账号指引 + 本地配置备份 + 专口拦截 + 进程实审',
      why: '修改客户端配置前自动计算 SHA-256 留存备份，支持随时一键逐字节无损还原。',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);

    return Container(
      width: 380,
      decoration: BoxDecoration(
        color: theme.backgroundAlt,
        border: Border(left: BorderSide(color: theme.line)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 28,
            offset: const Offset(-8, 0),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
            child: Row(
              children: [
                MorewaterShieldGlyph(size: 18, color: theme.glow, active: true),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '30 秒图解指南与术语对照',
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onClose,
                  icon: Icon(Icons.close_rounded, size: 18, color: theme.soft),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: theme.line),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                MorewaterPanel(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  radius: 14,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '鼠标悬停显示专业术语提示',
                              style: TextStyle(
                                color: theme.ink,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '开启后移到指标上可看底层端口原理；关闭则保持极简清爽。',
                              style: TextStyle(
                                color: theme.soft,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: showTechnicalHints,
                        activeThumbColor: theme.glow,
                        onChanged: onToggleHints,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '平时怎么用最省心？',
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                _guideStep(
                  theme,
                  '1',
                  '看顶部状态灯即可安心',
                  '绿灯代表专口、固定海外出口与断线熔断全部在线，日常国内网站直连不受影响。',
                ),
                const SizedBox(height: 8),
                _guideStep(
                  theme,
                  '2',
                  '从「AI 应用与启动」安全打开客户端',
                  '自动注入专口与防 QUIC 参数；开启「桌面单图标守护」后直接点程序坞也受保护。',
                ),
                const SizedBox(height: 8),
                _guideStep(
                  theme,
                  '3',
                  '换节点后看一眼「纯净度与 IP 体检」',
                  '自动识别机场轮换池与机房/住宅属性，优先选净度 B 级及以上的单出口节点。',
                ),
                const SizedBox(height: 16),
                Text(
                  '大白话 ↔ 底层技术对照表',
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in _glossary) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: theme.panel,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.plain,
                                style: TextStyle(
                                  color: theme.ink,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              item.tech,
                              style: TextStyle(
                                color: theme.glow,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.why,
                          style: TextStyle(
                            color: theme.soft,
                            fontSize: 10.5,
                            height: 1.38,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (onboardingDismissed) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.ink,
                      side: BorderSide(color: theme.line),
                    ),
                    onPressed: onRestoreOnboarding,
                    child: const Text('在总览顶部重新展开新手三步引导'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _guideStep(
    MorewaterTheme theme,
    String num,
    String title,
    String detail,
  ) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.glow,
              shape: BoxShape.circle,
            ),
            child: Text(
              num,
              style: const TextStyle(
                color: Color(0xFF041017),
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    color: theme.soft,
                    fontSize: 10.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 可视化固定海外节点选择抽屉（彻底替代密集的原生 DropdownButton）。
Future<void> showAiNodePickerSheet(BuildContext context, WidgetRef ref) async {
  final rawAll = ref.read(beginnerHomeControllerProvider).laneAllCandidates();
  final allCandidates = rawAll
      .where((c) => isAiSupportedRegion(c.countryCode) != false)
      .toList();

  if (allCandidates.isEmpty) {
    final hasProfiles = ref.read(profilesProvider).isNotEmpty;
    globalState.showNotifier(
      !hasProfiles
          ? '请先前往左侧「订阅」导入有效配置，再选择 AI 护航海外节点'
          : (rawAll.isNotEmpty
                ? '当前订阅仅检出受限地区节点（如 HK/CN/RU），AI 护航仅允许绑定美/日/新/英等合规地区节点'
                : '当前尚未加载出可用代理节点，请先确认订阅有效或开启主连接刷新'),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) => _AiNodePickerModal(candidates: allCandidates),
  );
}

class _AiNodePickerModal extends ConsumerStatefulWidget {
  final List<SmartProxyCandidate> candidates;

  const _AiNodePickerModal({required this.candidates});

  @override
  ConsumerState<_AiNodePickerModal> createState() => _AiNodePickerModalState();
}

class _AiNodePickerModalState extends ConsumerState<_AiNodePickerModal> {
  String _selectedCountry = 'ALL';
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);

    final countries = <String>{
      for (final c in widget.candidates) c.countryCode.toUpperCase(),
    }.toList()..sort();

    final filtered = widget.candidates.where((c) {
      if (_selectedCountry != 'ALL' &&
          c.countryCode.toUpperCase() != _selectedCountry) {
        return false;
      }
      if (_query.trim().isNotEmpty &&
          !c.proxyName.toLowerCase().contains(_query.trim().toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 580),
          child: MorewaterPanel(
            active: true,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    MorewaterShieldGlyph(
                      size: 20,
                      color: theme.glow,
                      active: true,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '选择 AI 专属固定海外节点',
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '已自动过滤受限地区节点；锁定单一高净度节点可避免跨区风控校验',
                            style: TextStyle(color: theme.soft, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: theme.soft),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Search + Country Segmented Filter Pills
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: TextField(
                          onChanged: (v) => setState(() => _query = v),
                          style: TextStyle(color: theme.ink, fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: '搜索节点名称（如 US / 日本 / IPLC / 专线）…',
                            hintStyle: TextStyle(
                              color: theme.muted,
                              fontSize: 12,
                            ),
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 16,
                              color: theme.muted,
                            ),
                            filled: true,
                            fillColor: theme.background.withValues(alpha: 0.55),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 0,
                              horizontal: 10,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: theme.line),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: theme.glow),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _countryPill(theme, 'ALL', '全部合规地区 (${widget.candidates.length})'),
                      for (final code in countries)
                        _countryPill(theme, code, code),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 350,
                          mainAxisExtent: 64,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: filtered.length,
                    itemBuilder: (context, idx) {
                      final item = filtered[idx];
                      final selected = summary.pinnedNode == item.proxyName;
                      final delay = ref.watch(
                        delayProvider(proxyName: item.proxyName, testUrl: null),
                      );
                      final cachedPurity = runtime.purityByProxy[item.proxyName];
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.of(context).pop();
                          ref
                              .read(aiShieldControllerProvider)
                              .selectAiNode(item, context: context);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? theme.panelActive
                                : theme.background.withValues(alpha: 0.52),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected ? theme.glow : theme.line,
                              width: selected ? 1.3 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.glow.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  item.countryCode.toUpperCase(),
                                  style: TextStyle(
                                    color: theme.glow,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      stripLeadingFlagEmoji(item.proxyName),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 12,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      cachedPurity != null
                                          ? '净度 ${cachedPurity.tier.label} · ${cachedPurity.lineTypeLabel}'
                                          : '分组：${item.groupName}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: cachedPurity != null
                                            ? theme.aqua
                                            : theme.muted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                delay != null && delay > 0
                                    ? '$delay ms'
                                    : (delay != null && delay <= 0
                                          ? '超时'
                                          : '待测'),
                                style: TextStyle(
                                  color: delay != null && delay > 0
                                      ? theme.aqua
                                      : theme.muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _countryPill(MorewaterTheme theme, String code, String label) {
    final active = _selectedCountry == code;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() => _selectedCountry = code),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: active ? theme.glow : theme.background.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? theme.glow : theme.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? const Color(0xFF041017) : theme.soft,
              fontSize: 11,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// 剥离机场节点名前缀国旗 Emoji，保持界面 100% 纯净无 Emoji 视觉纪律（底层选中值仍用原名）。
String stripLeadingFlagEmoji(String raw) {
  final cleaned = raw.replaceAll(
    RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true),
    '',
  );
  final trimmed = cleaned.trimLeft();
  return trimmed.isEmpty ? raw : trimmed;
}
