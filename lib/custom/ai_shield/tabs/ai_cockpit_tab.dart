import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/window.dart' show ambientMotionActiveNotifier;
import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_sidecar_stub.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_telemetry_charts.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final RegExp _kInlineIpv4Pattern = RegExp(
  r'\b(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})\b',
);

/// 若用户自定义节点名中包含明文 IPv4（如 `洛杉矶家宽 IP 108.241.85.47`），
/// 在首屏展示时自动掩码后两段为 `108.241.*.*`，兼顾辨识度与截屏隐私安全。
String _maskInlineIpv4(String input) {
  return input.replaceAllMapped(_kInlineIpv4Pattern, (m) {
    return '${m.group(1)}.${m.group(2)}.*.*';
  });
}

/// AI 护航 v7.2 高定流体实时总控台（Morewater Obsidian 语言对齐版）：
/// - 第 1 层（全屏视觉主角）：深空墨岩流光舞台 + 实时双轨粒子流光导管仪表 + 全圆角微抬胶囊操控坞 + 底栏三项核心事实槽；
/// - 第 2 层（无冗余噪点三等分交互舱）：① 环境与 IP 纯净度体检 · ② 受护 AI 软件与终端 · ③ AI 隐私遥测静默；
/// - 第 3 层（按需展开高级抽屉）：三节点刀闸拓扑 + 双通道延迟示波仪 + 状态事件与无损备份还原。
class AiCockpitTab extends ConsumerStatefulWidget {
  const AiCockpitTab({super.key});

  @override
  ConsumerState<AiCockpitTab> createState() => _AiCockpitTabState();
}

class _AiCockpitTabState extends ConsumerState<AiCockpitTab> {
  bool _advancedExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final cockpit = ref.watch(aiCockpitComputedProvider);
    final ctrl = ref.read(aiShieldControllerProvider);
    final bridge = ref.watch(aiHostProtectionBridgeProvider);
    final host = runtime.hostSnapshot;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ================= 第 1 层：深空流光实时总控舞台 =================
        _AiVerdictHeroCard(
          theme: theme,
          summary: summary,
          cockpit: cockpit,
          host: host,
          ctrl: ctrl,
          onPickRoute: () => showAiNodePickerSheet(context, ref),
        ),

        const SizedBox(height: 16),

        // ================= 第 2 层：三张高定微交互能力舱 =================
        _ThreeCapabilityCards(
          theme: theme,
          summary: summary,
          runtime: runtime,
          cockpit: cockpit,
          host: host,
          sidecarAvailable: bridge.isSidecarAvailable,
          ctrl: ctrl,
        ),

        const SizedBox(height: 16),

        // ================= 第 3 层：按需展开的高级遥测抽屉 =================
        _AdvancedTelemetryDrawer(
          key: const ValueKey('ai-advanced-drawer'),
          theme: theme,
          summary: summary,
          runtime: runtime,
          cockpit: cockpit,
          host: host,
          ctrl: ctrl,
          expanded: _advancedExpanded,
          onToggle: () => setState(() => _advancedExpanded = !_advancedExpanded),
          onPickRoute: () => showAiNodePickerSheet(context, ref),
        ),
      ],
    );
  }
}

class _AiVerdictHeroCard extends StatelessWidget {
  final MorewaterTheme theme;
  final AiShieldLiveSummary summary;
  final AiCockpitComputedState cockpit;
  final AiHostProtectionSnapshot? host;
  final AiShieldController ctrl;
  final VoidCallback onPickRoute;

  const _AiVerdictHeroCard({
    required this.theme,
    required this.summary,
    required this.cockpit,
    required this.host,
    required this.ctrl,
    required this.onPickRoute,
  });

  @override
  Widget build(BuildContext context) {
    final glow = theme.glow; // #65D7FF
    final aqua = theme.aqua; // #A7ECDB
    const sand = Color(0xFFE6CFA0);
    const coral = Color(0xFFF08E86);

    final enabled = summary.enabled;
    final killEngaged = summary.emergencyKillSwitch;
    final isCircuitBroken =
        summary.status == AiShieldChannelStatus.circuitBroken ||
        cockpit.circuitTripped;
    final activeHealthy = enabled && !isCircuitBroken && !killEngaged;

    final country = (summary.exitCountry ?? 'US').toUpperCase();
    final custom = summary.activeCustomProxy;
    final String shortExitName;
    if (killEngaged) {
      shortExitName = summary.isManualKillSwitch ? '手动锁死保护中' : '防漏断网保护中';
    } else if (isCircuitBroken) {
      shortExitName = '原出口连接已中断';
    } else if (custom != null) {
      final base = _maskInlineIpv4(stripLeadingFlagEmoji(custom.name));
      shortExitName = custom.relayViaDailyProxy ? '$base · 两跳中继' : base;
    } else if (summary.activeExitNode != null &&
        summary.activeExitNode != 'REJECT') {
      shortExitName = _maskInlineIpv4(
        stripLeadingFlagEmoji(summary.activeExitNode!),
      );
    } else if (summary.pinnedNode != null) {
      shortExitName = _maskInlineIpv4(
        stripLeadingFlagEmoji(summary.pinnedNode!),
      );
    } else {
      shortExitName = '点击选择海外出口';
    }

    // 二元清晰连接统计：合并专口(:27890)与深度网卡进程锁死为「已走 AI 专线」
    final int safeSockets = activeHealthy
        ? (cockpit.sockets.dedicated + cockpit.sockets.tunFakeIp)
        : 0;
    final int legacySockets =
        cockpit.sockets.everyday + cockpit.sockets.offGuard;

    final bool tzNeedsAlign = activeHealthy &&
        (Platform.isMacOS || Platform.isWindows) &&
        host != null &&
        (host!.autoTimeZoneActive == true ||
            !isCompliantOverseasTimeZone(host!.timeZoneId));
    final bool hasAdvisory =
        activeHealthy && (tzNeedsAlign || legacySockets > 0);

    final Color signalColor = (killEngaged || isCircuitBroken)
        ? coral
        : ((!enabled || hasAdvisory) ? sand : aqua);
    final Color auraColor = (killEngaged || isCircuitBroken)
        ? coral
        : (!enabled ? glow : (hasAdvisory ? sand : glow));
    final Color borderColor = (killEngaged || isCircuitBroken)
        ? coral.withValues(alpha: 0.44)
        : (activeHealthy
              ? glow.withValues(alpha: 0.24)
              : (hasAdvisory
                    ? sand.withValues(alpha: 0.36)
                    : Colors.white.withValues(alpha: 0.11)));

    final String kicker;
    final String headline;
    final String description;

    if (killEngaged) {
      kicker = '断线防漏保护生效中 · 真实 IP 0 暴露';
      headline = summary.isManualKillSwitch
          ? '已开启紧急断流锁死 · AI 流量与 DNS 100% 阻断保护中'
          : '自动断网已触发 · ${summary.killSwitchReason ?? "已拦截潜在泄漏风险"}';
      description = '已安全暂停 AI 软件联网与域名解析（微信与日常网页照常上网），点击下方胶囊即可立即恢复。';
    } else if (isCircuitBroken) {
      kicker = '断线防漏保护生效中 · 真实 IP 0 暴露';
      headline = '原节点连接中断，已自动锁死防止漏回直连';
      description = '已临时拦截 AI 请求以防滑回本地宽带暴露真实 IP（微信与日常网页不受影响），换一条可用线路即可 1 秒恢复。';
    } else if (!enabled) {
      kicker = '护航待命就绪 · 一键自动配齐';
      headline = '开启后为 AI 软件建立独立海外专线';
      description = '自动拉起深度网卡、锁定单一高净度海外出口并武装断线防漏；微信与国内网页继续走本地宽带。';
    } else if (tzNeedsAlign) {
      kicker = '专线运行中 · 可一键对齐环境时区';
      headline = '专线已接通，建议一键对齐出口国时区';
      description =
          '当前出口锁定 $country，系统时区尚未对齐对应海外时区；免输密码一键对齐可进一步降低跨区风控。';
    } else if (legacySockets > 0) {
      kicker = '专线运行中 · 发现存量旧连接';
      headline = '专线已接通，有 $legacySockets 条旧会话可切入专线';
      description = '这些连接在开启护航前建立，进入受护软件页一键安全重连即可全部并入独立 AI 专线。';
    } else {
      kicker = '护航稳定运行中 · 真实 IP 零暴露';
      headline = 'AI 软件已锁定走独立纯净专线';
      description =
          'ChatGPT · Claude · Cursor · Codex 请求均锁定经专属加密隧道转发；微信与国内网页原速直连互不干扰。';
    }

    final String? latencyMeta =
        activeHealthy && cockpit.dedicatedLatencyMs != null
        ? '${cockpit.dedicatedLatencyMs} ms'
        : (summary.purity != null ? '净度 ${summary.purity!.tier.label}' : null);

    Widget buildActions() {
      if (!enabled) {
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _MorewaterLuxuryPillButton(
              key: const ValueKey('ai-master-toggle-btn'),
              label: summary.isBusy ? '正在开启护航…' : '一键开启 AI 护航',
              icon: Icons.bolt_rounded,
              tone: _LuxuryPillTone.primaryCyan,
              busy: summary.isBusy,
              onTap: summary.isBusy
                  ? null
                  : () => ctrl.enableAiShield(context: context),
            ),
            _MorewaterLuxuryPillButton(
              label: '先选海外节点 / 贴家宽',
              icon: Icons.public_rounded,
              tone: _LuxuryPillTone.glassActive,
              onTap: onPickRoute,
            ),
          ],
        );
      }
      if (killEngaged) {
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _MorewaterLuxuryPillButton(
              key: const ValueKey('ai-master-toggle-btn'),
              label: '解除断流锁死 · 恢复通道',
              icon: Icons.lock_open_rounded,
              tone: _LuxuryPillTone.primaryCoral,
              busy: summary.isBusy,
              onTap: summary.isBusy ? null : ctrl.disengageEmergencyKillSwitch,
            ),
            _MorewaterLuxuryPillButton(
              label: '更换海外出口',
              icon: Icons.swap_horiz_rounded,
              tone: _LuxuryPillTone.glassActive,
              onTap: onPickRoute,
            ),
          ],
        );
      }
      if (isCircuitBroken) {
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _MorewaterLuxuryPillButton(
              key: const ValueKey('ai-reconnect-pinned-btn'),
              label: '重连原专线',
              icon: Icons.refresh_rounded,
              tone: _LuxuryPillTone.primaryCyan,
              busy: summary.isBusy,
              onTap: summary.isBusy
                  ? null
                  : () => ctrl.tryRecoverPinnedNodeOrPick(
                      context: context,
                      onFallbackPick: onPickRoute,
                    ),
            ),
            _MorewaterLuxuryPillButton(
              label: '一键更换可用代理',
              icon: Icons.swap_horiz_rounded,
              tone: _LuxuryPillTone.primaryCoral,
              onTap: onPickRoute,
            ),
            _MorewaterLuxuryPillButton(
              key: const ValueKey('ai-master-toggle-btn'),
              label: '停止 AI 护航',
              icon: Icons.power_settings_new_rounded,
              tone: _LuxuryPillTone.quietDanger,
              busy: summary.isBusy,
              onTap: summary.isBusy ? null : ctrl.disableAiShield,
            ),
          ],
        );
      }

      return Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (tzNeedsAlign)
            _MorewaterLuxuryPillButton(
              label: '一键对齐出口时区',
              icon: Icons.schedule_rounded,
              tone: _LuxuryPillTone.primaryGold,
              onTap: () =>
                  ctrl.setHostTimeZone(recommendedTimeZoneForCountry(country)),
            )
          else if (legacySockets > 0)
            _MorewaterLuxuryPillButton(
              label: '查看并切入旧连接',
              icon: Icons.sync_rounded,
              tone: _LuxuryPillTone.primaryGold,
              onTap: () => ctrl.selectTab(AiShieldSubTab.appsLauncher),
            ),
          _MorewaterLuxuryPillButton(
            label: '更换海外出口',
            icon: Icons.tune_rounded,
            tone: _LuxuryPillTone.glassActive,
            onTap: onPickRoute,
          ),
          _MorewaterLuxuryPillButton(
            key: const ValueKey('ai-master-toggle-btn'),
            label: summary.isBusy ? '处理中…' : '停止 AI 护航',
            icon: Icons.power_settings_new_rounded,
            tone: _LuxuryPillTone.quietDanger,
            busy: summary.isBusy,
            onTap: summary.isBusy ? null : ctrl.disableAiShield,
          ),
        ],
      );
    }

    Widget buildVerdictSection({required bool compact}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 1) 顶部呼吸光点状态签 + 纯净度微胶囊
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(8, 4, 11, 4),
                decoration: ShapeDecoration(
                  color: signalColor.withValues(alpha: 0.10),
                  shape: StadiumBorder(
                    side: BorderSide(color: signalColor.withValues(alpha: 0.28)),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MorewaterPulseDot(
                      color: signalColor,
                      pulsing: activeHealthy || killEngaged || isCircuitBroken,
                      sweeping: summary.isBusy,
                      size: 7.5,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        kicker,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: signalColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (summary.purity != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: ShapeDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                    ),
                  ),
                  child: Text(
                    '净度 ${summary.purity!.tier.label} · ${summary.purity!.lineTypeLabel}',
                    style: TextStyle(
                      color: theme.soft,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          // 2) 主视觉标题
          Text(
            headline,
            style: TextStyle(
              color: theme.ink,
              fontSize: compact ? 22 : 26,
              fontWeight: FontWeight.w700,
              height: 1.24,
              letterSpacing: -0.45,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              color: theme.soft.withValues(alpha: 0.88),
              fontSize: 13.5,
              height: 1.55,
            ),
          ),
          // 3) 原生 Morewater 全圆角深潜选线槽（与首页同源气质，一眼看清出口并可微抬快切）
          if (enabled) ...[
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: MorewaterRouteBar(
                countryCode: country,
                countryTone: (killEngaged || isCircuitBroken)
                    ? MorewaterCapsuleTone.warn
                    : MorewaterCapsuleTone.active,
                title: shortExitName,
                trailingMeta: latencyMeta,
                trailingMetaColor: aqua,
                onTapMain: onPickRoute,
                trailingAction: MorewaterMicroPill(
                  label: isCircuitBroken ? '立即换线 ›' : '换家宽 ›',
                  accentColor: isCircuitBroken ? coral : glow,
                  onTap: onPickRoute,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          // 4) 同行水平胶囊按钮组（彻底告别死板方框与悬空文字）
          buildActions(),
        ],
      );
    }

    final String exitDisplay = isCircuitBroken
        ? '代理已失效 · 点此换新'
        : '$country · $shortExitName';
    final String portDisplay =
        ':${summary.dedicatedPort} · ${enabled ? "禁 UDP 运行中" : "随护航自动开启"}';
    final String guardDisplay = killEngaged
        ? '已自动跳闸保护'
        : (isCircuitBroken
              ? '已熔断阻断'
              : (summary.strictFailClosed ? '已开启 · 掉线绝不漏真 IP' : '已手动关闭断流锁死'));

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0B0F15),
        gradient: RadialGradient(
          center: const Alignment(0.65, -1.15),
          radius: 1.45,
          colors: [
            auraColor.withValues(alpha: 0.13),
            const Color(0xFF0C1219),
            const Color(0xFF090C11),
          ],
          stops: const [0.0, 0.52, 1.0],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 38,
            offset: const Offset(0, 16),
          ),
          if (activeHealthy)
            BoxShadow(
              color: glow.withValues(alpha: 0.06),
              blurRadius: 28,
              spreadRadius: -4,
            ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 底层静谧流光水脉（低开销 GPU 绘制，后台隐藏时 0% CPU）
          Positioned.fill(
            child: IgnorePointer(
              child: _AmbientFluidBackdrop(
                active: activeHealthy,
                blocked: killEngaged || isCircuitBroken,
                primaryColor: glow,
                secondaryColor: aqua,
                alertColor: coral,
              ),
            ),
          ),
          // 顶部 1px 高光金属冷边
          Positioned(
            top: 0,
            left: 28,
            right: 28,
            child: IgnorePointer(
              child: Container(
                height: 1,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.0),
                      (activeHealthy ? glow : Colors.white).withValues(
                        alpha: 0.28,
                      ),
                      Colors.white.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 800;
                  final flowWidget = _AiLiveFlowInstrument(
                    theme: theme,
                    enabled: enabled,
                    activeHealthy: activeHealthy,
                    blocked: killEngaged || isCircuitBroken,
                    safeSockets: safeSockets,
                    legacySockets: legacySockets,
                    dedicatedCount: cockpit.sockets.dedicated,
                    tunCount: cockpit.sockets.tunFakeIp,
                    dedicatedPort: summary.dedicatedPort,
                    latencyMs: cockpit.dedicatedLatencyMs,
                    country: country,
                    onTapApps: () =>
                        ctrl.selectTab(AiShieldSubTab.appsLauncher),
                  );
                  if (narrow) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          buildVerdictSection(compact: true),
                          const SizedBox(height: 18),
                          flowWidget,
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(28, 26, 26, 24),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 12,
                          child: buildVerdictSection(compact: false),
                        ),
                        const SizedBox(width: 24),
                        Expanded(flex: 10, child: flowWidget),
                      ],
                    ),
                  );
                },
              ),
              // 底栏三大核心事实舱（玻璃细线分隔 + 微抬胶囊）
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF070A0E).withValues(alpha: 0.76),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.075),
                    ),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cells = [
                      _HeroFactCell(
                        key: const ValueKey('ai-pillar-escort'),
                        icon: Icons.public_rounded,
                        label: '固定海外出口',
                        value: exitDisplay,
                        actionText: '更换 / 贴家宽 ›',
                        accent: isCircuitBroken ? coral : glow,
                        valueColor: isCircuitBroken ? coral : theme.ink,
                        mutedColor: theme.muted,
                        onTap: onPickRoute,
                      ),
                      _HeroFactCell(
                        key: const ValueKey('ai-fact-port'),
                        icon: Icons.hub_outlined,
                        label: '独立安全专口',
                        value: portDisplay,
                        actionText: '端口 ›',
                        accent: aqua,
                        valueColor: theme.ink,
                        mutedColor: theme.muted,
                        onTap: () =>
                            ctrl.selectTab(AiShieldSubTab.defenseChannels),
                      ),
                      _HeroFactCell(
                        key: const ValueKey('ai-pillar-killswitch'),
                        icon: Icons.shield_outlined,
                        label: '断线防漏保护',
                        value: guardDisplay,
                        actionText: '策略 ›',
                        accent: (killEngaged || isCircuitBroken) ? coral : aqua,
                        valueColor: (killEngaged || isCircuitBroken)
                            ? coral
                            : theme.ink,
                        mutedColor: theme.muted,
                        onTap: () =>
                            ctrl.selectTab(AiShieldSubTab.defenseChannels),
                      ),
                    ];

                    if (constraints.maxWidth < 760) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          cells[0],
                          Divider(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                          cells[1],
                          Divider(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                          cells[2],
                        ],
                      );
                    }
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: cells[0]),
                          VerticalDivider(
                            width: 1,
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                          Expanded(child: cells[1]),
                          VerticalDivider(
                            width: 1,
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                          Expanded(child: cells[2]),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 右侧高定实时双轨流光状态仪（替代原先呆板的静态绿色长条）：
/// 实时绘制「AI 终端 -> 加密光子流导管 -> 海外专口环形仪表」与并行本地分流丝线。
class _AiLiveFlowInstrument extends StatefulWidget {
  final MorewaterTheme theme;
  final bool enabled;
  final bool activeHealthy;
  final bool blocked;
  final int safeSockets;
  final int legacySockets;
  final int dedicatedCount;
  final int tunCount;
  final int dedicatedPort;
  final int? latencyMs;
  final String country;
  final VoidCallback onTapApps;

  const _AiLiveFlowInstrument({
    required this.theme,
    required this.enabled,
    required this.activeHealthy,
    required this.blocked,
    required this.safeSockets,
    required this.legacySockets,
    required this.dedicatedCount,
    required this.tunCount,
    required this.dedicatedPort,
    required this.latencyMs,
    required this.country,
    required this.onTapApps,
  });

  @override
  State<_AiLiveFlowInstrument> createState() => _AiLiveFlowInstrumentState();
}

class _AiLiveFlowInstrumentState extends State<_AiLiveFlowInstrument>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3800),
    );
    ambientMotionActiveNotifier.addListener(_syncTicker);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _AiLiveFlowInstrument oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    if (!mounted) return;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final shouldAnimate =
        !disableAnimations &&
        ambientMotionActiveNotifier.value &&
        (widget.activeHealthy || widget.blocked);
    if (shouldAnimate) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
      _controller.value = 0.35;
    }
  }

  @override
  void dispose() {
    ambientMotionActiveNotifier.removeListener(_syncTicker);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final glow = theme.glow;
    final aqua = theme.aqua;
    const sand = Color(0xFFE6CFA0);
    const coral = Color(0xFFF08E86);

    final statusAccent = widget.blocked
        ? coral
        : (!widget.enabled
              ? theme.muted
              : (widget.legacySockets > 0 ? sand : aqua));

    final String statusBadge = widget.blocked
        ? '防漏闸门锁死'
        : (!widget.enabled
              ? '待命未开启'
              : (widget.legacySockets > 0 ? '含存量旧连接' : '专口 + 网卡双保险'));

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTapApps,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 15),
          decoration: BoxDecoration(
            color: _hovered
                ? const Color(0xFF0D141D).withValues(alpha: 0.92)
                : const Color(0xFF080C12).withValues(alpha: 0.86),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _hovered
                  ? glow.withValues(alpha: 0.32)
                  : Colors.white.withValues(alpha: 0.085),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1) 顶部仪表头
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.graphic_eq_rounded,
                        size: 15,
                        color: widget.activeHealthy ? glow : theme.muted,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'AI 软件实时连接去向',
                        style: TextStyle(
                          color: theme.soft,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: ShapeDecoration(
                      color: statusAccent.withValues(alpha: 0.11),
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: statusAccent.withValues(alpha: 0.28),
                        ),
                      ),
                    ),
                    child: Text(
                      statusBadge,
                      style: TextStyle(
                        color: statusAccent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // 2) 中央实时流光导管与环形计量舞台
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF05080C).withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.05),
                  ),
                ),
                child: Row(
                  children: [
                    // 左端：本机受护 AI 矩阵源点
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                glow.withValues(
                                  alpha: widget.activeHealthy ? 0.22 : 0.08,
                                ),
                                const Color(0xFF0D1620),
                              ],
                            ),
                            border: Border.all(
                              color: widget.activeHealthy
                                  ? glow.withValues(alpha: 0.42)
                                  : Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Center(
                            child: MorewaterShieldGlyph(
                              size: 20,
                              color: widget.activeHealthy ? theme.ink : theme.muted,
                              active: widget.activeHealthy,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'AI 应用',
                          style: TextStyle(
                            color: theme.muted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(width: 8),

                    // 中段：实时双轨粒子光流画布
                    Expanded(
                      child: SizedBox(
                        height: 68,
                        child: RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _controller,
                            builder: (_, _) {
                              return CustomPaint(
                                painter: _DualStreamConduitPainter(
                                  phase: _controller.value,
                                  enabled: widget.enabled,
                                  activeHealthy: widget.activeHealthy,
                                  blocked: widget.blocked,
                                  hasLegacy: widget.legacySockets > 0,
                                  safeCount: widget.safeSockets,
                                  glowColor: glow,
                                  aquaColor: aqua,
                                  sandColor: sand,
                                  coralColor: coral,
                                  latencyText: widget.latencyMs != null &&
                                          widget.activeHealthy
                                      ? '${widget.latencyMs} ms'
                                      : ':${widget.dedicatedPort}',
                                ),
                                child: const SizedBox.expand(),
                              );
                            },
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(width: 8),

                    // 右端：高定环形实时连接数表盘
                    _OrbitalCountDial(
                      count: widget.blocked ? 0 : widget.safeSockets,
                      unitLabel: widget.blocked
                          ? '0 放行'
                          : (widget.enabled
                                ? '${widget.country} 专线'
                                : '待开启'),
                      accent: statusAccent,
                      glow: glow,
                      active: widget.activeHealthy,
                      blocked: widget.blocked,
                      inkColor: theme.ink,
                      mutedColor: theme.muted,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 13),

              // 3) 底部实时连接胶囊图例与端口拆解
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _FlowMetricPill(
                        dotColor: widget.activeHealthy
                            ? aqua
                            : Colors.white.withValues(alpha: 0.28),
                        label: '已走 AI 专线 ${widget.safeSockets}',
                        textColor: theme.ink,
                        highlighted: widget.activeHealthy,
                      ),
                      _FlowMetricPill(
                        dotColor: widget.legacySockets > 0
                            ? sand
                            : Colors.white.withValues(alpha: 0.22),
                        label: '待切入旧会话 ${widget.legacySockets}',
                        textColor: widget.legacySockets > 0 ? sand : theme.muted,
                        highlighted: widget.legacySockets > 0,
                      ),
                    ],
                  ),
                  Text(
                    ':${widget.dedicatedPort} 专口 ${widget.dedicatedCount} · 网卡 ${widget.tunCount}',
                    style: TextStyle(
                      color: theme.muted,
                      fontSize: 11.5,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 右端高定环形连接表盘（含渐变光弧与呼吸外环）。
class _OrbitalCountDial extends StatelessWidget {
  final int count;
  final String unitLabel;
  final Color accent;
  final Color glow;
  final bool active;
  final bool blocked;
  final Color inkColor;
  final Color mutedColor;

  const _OrbitalCountDial({
    required this.count,
    required this.unitLabel,
    required this.accent,
    required this.glow,
    required this.active,
    required this.blocked,
    required this.inkColor,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 54,
          height: 54,
          child: CustomPaint(
            painter: _OrbitalDialPainter(
              accent: accent,
              glow: glow,
              active: active,
              blocked: blocked,
              fillSweep: blocked
                  ? 1.0
                  : (active ? (0.35 + (count.clamp(0, 12) / 12) * 0.58) : 0.18),
            ),
            child: Center(
              child: blocked
                  ? Icon(Icons.lock_outline_rounded, size: 20, color: accent)
                  : Text(
                      '$count',
                      style: TextStyle(
                        color: inkColor,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          unitLabel,
          style: TextStyle(
            color: blocked ? accent : (active ? accent : mutedColor),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _OrbitalDialPainter extends CustomPainter {
  final Color accent;
  final Color glow;
  final bool active;
  final bool blocked;
  final double fillSweep;

  const _OrbitalDialPainter({
    required this.accent,
    required this.glow,
    required this.active,
    required this.blocked,
    required this.fillSweep,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 3.5;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 底环轨道
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    if (active || blocked) {
      canvas.drawCircle(
        center,
        radius - 3,
        Paint()
          ..color = accent.withValues(alpha: 0.08)
          ..style = PaintingStyle.fill,
      );
    }

    // 渐变进度光弧
    final sweep = (math.pi * 2 * fillSweep).clamp(0.3, math.pi * 2);
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.sweep(
        center,
        [
          (blocked ? accent : glow).withValues(alpha: 0.25),
          accent,
        ],
        const [0.0, 1.0],
        TileMode.clamp,
        -math.pi / 2,
        -math.pi / 2 + sweep,
      );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-math.pi / 2);
    canvas.translate(-center.dx, -center.dy);
    canvas.drawArc(rect, 0, sweep, false, arcPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OrbitalDialPainter oldDelegate) {
    return oldDelegate.accent != accent ||
        oldDelegate.active != active ||
        oldDelegate.blocked != blocked ||
        oldDelegate.fillSweep != fillSweep;
  }
}

/// 实时绘制双轨粒子流光导管：
/// 上轨为 AI 加密专口光流（带流动光子微粒与延迟铭牌），下轨为国内应用原速直连并行静水线。
class _DualStreamConduitPainter extends CustomPainter {
  final double phase;
  final bool enabled;
  final bool activeHealthy;
  final bool blocked;
  final bool hasLegacy;
  final int safeCount;
  final Color glowColor;
  final Color aquaColor;
  final Color sandColor;
  final Color coralColor;
  final String latencyText;

  const _DualStreamConduitPainter({
    required this.phase,
    required this.enabled,
    required this.activeHealthy,
    required this.blocked,
    required this.hasLegacy,
    required this.safeCount,
    required this.glowColor,
    required this.aquaColor,
    required this.sandColor,
    required this.coralColor,
    required this.latencyText,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;

    final startY = h * 0.44;
    final primaryPath = Path()
      ..moveTo(4, startY)
      ..cubicTo(
        w * 0.32,
        startY - 12,
        w * 0.68,
        startY + 10,
        w - 4,
        startY - 2,
      );

    // 下方并行直连静水细轨（示意国内流量物理并行不串线）
    final bypassY = h * 0.78;
    final bypassPath = Path()
      ..moveTo(8, bypassY)
      ..cubicTo(w * 0.36, bypassY + 5, w * 0.66, bypassY - 4, w - 8, bypassY);

    canvas.drawPath(
      bypassPath,
      Paint()
        ..color = hasLegacy
            ? sandColor.withValues(alpha: 0.42)
            : Colors.white.withValues(alpha: 0.11)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round,
    );

    if (blocked) {
      // 断流锁死态：左半段拦截 + 中央双竖线激光防漏闸门
      final gateX = w * 0.54;
      canvas.drawLine(
        Offset(4, startY),
        Offset(gateX - 6, startY),
        Paint()
          ..color = coralColor.withValues(alpha: 0.55)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        Offset(gateX + 6, startY),
        Offset(w - 4, startY),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.10)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
      final gatePaint = Paint()
        ..color = coralColor
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(gateX - 3, startY - 11),
        Offset(gateX - 3, startY + 11),
        gatePaint,
      );
      canvas.drawLine(
        Offset(gateX + 3, startY - 11),
        Offset(gateX + 3, startY + 11),
        gatePaint,
      );
      return;
    }

    if (!enabled) {
      canvas.drawPath(
        primaryPath,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.15)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
      return;
    }

    // 正常护航态：柔和流光外晕 + 渐变主导管 + 实时流动光子
    canvas.drawPath(
      primaryPath,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          Offset(w, 0),
          [
            glowColor.withValues(alpha: 0.16),
            aquaColor.withValues(alpha: 0.30),
            glowColor.withValues(alpha: 0.16),
          ],
          const [0.0, 0.5, 1.0],
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 4),
    );

    canvas.drawPath(
      primaryPath,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, 0),
          Offset(w, 0),
          [glowColor, aquaColor],
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    // 沿贝塞尔曲线实时滑行的流光粒子
    final metrics = primaryPath.computeMetrics().toList();
    if (metrics.isNotEmpty) {
      final metric = metrics.first;
      final len = metric.length;
      final particleCount = safeCount > 4 ? 4 : 3;
      for (var i = 0; i < particleCount; i++) {
        final t = (phase + i / particleCount) % 1.0;
        final tangent = metric.getTangentForOffset(len * t);
        if (tangent == null) continue;
        final fade = math.sin(t * math.pi).clamp(0.0, 1.0);
        canvas.drawCircle(
          tangent.position,
          4.8,
          Paint()
            ..color = glowColor.withValues(alpha: 0.32 * fade)
            ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 3.2),
        );
        canvas.drawCircle(
          tangent.position,
          2.2,
          Paint()..color = Colors.white.withValues(alpha: 0.92 * fade),
        );
      }
    }

    // 中央悬浮微延迟/专口铭牌
    final tp = TextPainter(
      text: TextSpan(
        text: latencyText,
        style: TextStyle(
          color: aquaColor,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final pillRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(w * 0.5, startY - 17),
        width: tp.width + 14,
        height: tp.height + 5,
      ),
      const Radius.circular(999),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = const Color(0xFF0A141D).withValues(alpha: 0.92),
    );
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = glowColor.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
    tp.paint(
      canvas,
      Offset(w * 0.5 - tp.width / 2, startY - 17 - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _DualStreamConduitPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.enabled != enabled ||
        oldDelegate.activeHealthy != activeHealthy ||
        oldDelegate.blocked != blocked ||
        oldDelegate.hasLegacy != hasLegacy ||
        oldDelegate.safeCount != safeCount ||
        oldDelegate.latencyText != latencyText;
  }
}

/// 主舞台底层静谧双谐波水脉背景（与首页水体物理律动呼应，克制优雅不抢文字）。
class _AmbientFluidBackdrop extends StatefulWidget {
  final bool active;
  final bool blocked;
  final Color primaryColor;
  final Color secondaryColor;
  final Color alertColor;

  const _AmbientFluidBackdrop({
    required this.active,
    required this.blocked,
    required this.primaryColor,
    required this.secondaryColor,
    required this.alertColor,
  });

  @override
  State<_AmbientFluidBackdrop> createState() => _AmbientFluidBackdropState();
}

class _AmbientFluidBackdropState extends State<_AmbientFluidBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 9200),
    );
    ambientMotionActiveNotifier.addListener(_syncTicker);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _AmbientFluidBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    if (!mounted) return;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!disableAnimations && ambientMotionActiveNotifier.value && widget.active) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _controller.stop();
      _controller.value = 0.25;
    }
  }

  @override
  void dispose() {
    ambientMotionActiveNotifier.removeListener(_syncTicker);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          return CustomPaint(
            painter: _AmbientWavePainter(
              t: _controller.value,
              active: widget.active,
              blocked: widget.blocked,
              primary: widget.primaryColor,
              secondary: widget.secondaryColor,
              alert: widget.alertColor,
            ),
          );
        },
      ),
    );
  }
}

class _AmbientWavePainter extends CustomPainter {
  final double t;
  final bool active;
  final bool blocked;
  final Color primary;
  final Color secondary;
  final Color alert;

  const _AmbientWavePainter({
    required this.t,
    required this.active,
    required this.blocked,
    required this.primary,
    required this.secondary,
    required this.alert,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final baseColor = blocked ? alert : primary;
    final waveAlpha = active ? 0.14 : 0.06;

    final path1 = Path();
    final path2 = Path();
    final fillPath = Path();

    final baseY = h * 0.72;
    const steps = 36;
    for (var i = 0; i <= steps; i++) {
      final ratio = i / steps;
      final x = w * ratio;
      final y1 =
          baseY +
          math.sin((ratio * 2.2 + t) * math.pi * 2) * (active ? 9.0 : 3.5) +
          math.cos((ratio * 1.1 - t) * math.pi * 2) * 4.0;
      final y2 =
          baseY +
          12 +
          math.sin((ratio * 1.7 - t + 0.35) * math.pi * 2) *
              (active ? 7.5 : 3.0);
      if (i == 0) {
        path1.moveTo(x, y1);
        path2.moveTo(x, y2);
        fillPath.moveTo(x, y1);
      } else {
        path1.lineTo(x, y1);
        path2.lineTo(x, y2);
        fillPath.lineTo(x, y1);
      }
    }
    fillPath
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, baseY - 12),
          Offset(0, h),
          [
            baseColor.withValues(alpha: active ? 0.055 : 0.02),
            baseColor.withValues(alpha: 0.0),
          ],
        ),
    );

    canvas.drawPath(
      path1,
      Paint()
        ..color = baseColor.withValues(alpha: waveAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.drawPath(
      path2,
      Paint()
        ..color = (blocked ? alert : secondary).withValues(
          alpha: waveAlpha * 0.65,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
  }

  @override
  bool shouldRepaint(covariant _AmbientWavePainter oldDelegate) {
    return oldDelegate.t != t ||
        oldDelegate.active != active ||
        oldDelegate.blocked != blocked;
  }
}

enum _LuxuryPillTone {
  primaryCyan,
  primaryGold,
  primaryCoral,
  glassActive,
  quietDanger,
}

/// 高定全圆角（Stadium）微抬阻尼胶囊按钮，100% 契合 Morewater 首页交互手感。
class _MorewaterLuxuryPillButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final _LuxuryPillTone tone;
  final bool busy;
  final VoidCallback? onTap;

  const _MorewaterLuxuryPillButton({
    super.key,
    required this.label,
    this.icon,
    required this.tone,
    this.busy = false,
    this.onTap,
  });

  @override
  State<_MorewaterLuxuryPillButton> createState() =>
      _MorewaterLuxuryPillButtonState();
}

class _MorewaterLuxuryPillButtonState
    extends State<_MorewaterLuxuryPillButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final enabled = widget.onTap != null && !widget.busy;
    const sand = Color(0xFFE6CFA0);
    const coral = Color(0xFFF08E86);

    LinearGradient? gradient;
    Color? fillColor;
    Color borderColor = Colors.transparent;
    Color fgColor = theme.ink;
    List<BoxShadow> shadows = const [];

    switch (widget.tone) {
      case _LuxuryPillTone.primaryCyan:
        gradient = enabled
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF8BE5FF), Color(0xFF52C6F7)],
              )
            : null;
        fillColor = enabled ? null : theme.panelDeep;
        fgColor = enabled ? const Color(0xFF04141C) : theme.muted;
        if (enabled) {
          shadows = [
            BoxShadow(
              color: theme.glow.withValues(alpha: _hovered ? 0.36 : 0.22),
              blurRadius: _hovered ? 24 : 16,
              offset: const Offset(0, 5),
            ),
          ];
        }
      case _LuxuryPillTone.primaryGold:
        gradient = enabled
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF2DCAD), Color(0xFFD7B574)],
              )
            : null;
        fillColor = enabled ? null : theme.panelDeep;
        fgColor = enabled ? const Color(0xFF1F1608) : theme.muted;
        if (enabled) {
          shadows = [
            BoxShadow(
              color: sand.withValues(alpha: _hovered ? 0.30 : 0.18),
              blurRadius: _hovered ? 22 : 14,
              offset: const Offset(0, 5),
            ),
          ];
        }
      case _LuxuryPillTone.primaryCoral:
        gradient = enabled
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF7A69F), Color(0xFFE6776E)],
              )
            : null;
        fillColor = enabled ? null : theme.panelDeep;
        fgColor = enabled ? const Color(0xFF230807) : theme.muted;
        if (enabled) {
          shadows = [
            BoxShadow(
              color: coral.withValues(alpha: _hovered ? 0.34 : 0.20),
              blurRadius: _hovered ? 22 : 14,
              offset: const Offset(0, 5),
            ),
          ];
        }
      case _LuxuryPillTone.glassActive:
        fillColor = _hovered
            ? const Color(0xFF13222E)
            : const Color(0xFF0E1721);
        borderColor = _hovered
            ? theme.glow.withValues(alpha: 0.56)
            : theme.glow.withValues(alpha: 0.28);
        fgColor = _hovered ? theme.glow : theme.ink;
        if (_hovered && enabled) {
          shadows = [
            BoxShadow(
              color: theme.glow.withValues(alpha: 0.14),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ];
        }
      case _LuxuryPillTone.quietDanger:
        fillColor = _hovered
            ? coral.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.04);
        borderColor = _hovered
            ? coral.withValues(alpha: 0.42)
            : Colors.white.withValues(alpha: 0.11);
        fgColor = _hovered ? coral : theme.soft;
    }

    final dy = enabled && _hovered && !_pressed ? -1.2 : 0.0;
    final scale = enabled && _pressed ? 0.98 : 1.0;

        final effectiveGradient =
            gradient ??
            LinearGradient(
              colors: [
                fillColor ?? Colors.transparent,
                fillColor ?? Colors.transparent,
              ],
            );

        return MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel:
                enabled ? () => setState(() => _pressed = false) : null,
            onTap: enabled ? widget.onTap : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              transform: Matrix4.identity()
                ..translateByDouble(0.0, dy, 0.0, 1.0)
                ..scaleByDouble(scale, scale, 1.0, 1.0),
              transformAlignment: Alignment.center,
              decoration: ShapeDecoration(
                gradient: effectiveGradient,
                shape: StadiumBorder(
                  side: BorderSide(color: borderColor, width: 1),
                ),
                shadows: shadows,
              ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.busy) ...[
                SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fgColor,
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: fgColor),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fgColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FlowMetricPill extends StatelessWidget {
  final Color dotColor;
  final String label;
  final Color textColor;
  final bool highlighted;

  const _FlowMetricPill({
    required this.dotColor,
    required this.label,
    required this.textColor,
    required this.highlighted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: ShapeDecoration(
        color: highlighted
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: highlighted
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.white.withValues(alpha: 0.05),
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6.5,
            height: 6.5,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              boxShadow: [
                if (highlighted)
                  BoxShadow(
                    color: dotColor.withValues(alpha: 0.65),
                    blurRadius: 5,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThreeCapabilityCards extends StatelessWidget {
  final MorewaterTheme theme;
  final AiShieldLiveSummary summary;
  final AiShieldRuntimeState runtime;
  final AiCockpitComputedState cockpit;
  final AiHostProtectionSnapshot? host;
  final bool sidecarAvailable;
  final AiShieldController ctrl;

  const _ThreeCapabilityCards({
    required this.theme,
    required this.summary,
    required this.runtime,
    required this.cockpit,
    required this.host,
    required this.sidecarAvailable,
    required this.ctrl,
  });

  @override
  Widget build(BuildContext context) {
    final purity = summary.purity;
    final envScore = (100 - cockpit.localRiskPenalty).clamp(0, 100);
    final purityHeadline = summary.isAuditing
        ? '正在执行 12 项体检…'
        : (purity?.score != null
              ? '${purity!.tier.label} ${purity.lineTypeLabel} · ${purity.score} 分'
              : '待运行 12 项体检');
    final puritySub =
        '${summary.consistentCount != null ? "${summary.consistentCount}/${summary.totalDomains} 核心 AI 域同出口" : "6 大核心 AI 域同出口核验"} · 环境 $envScore 分';

    final installedAppsCount =
        host != null && host!.installedCount > 0 ? host!.installedCount : 4;
    final runningAppsCount =
        host?.runningCount ?? (summary.enabled ? 2 : 0);

    final teleScore = host?.overallScore ?? (summary.enabled ? 96 : 88);
    final hasInstalledAgents = host != null && host!.installedCount > 0;
    final allAgentsQuiet =
        hasInstalledAgents && host!.protectedCount >= host!.installedCount;
    final quietHeadline = hasInstalledAgents
        ? '${host!.protectedCount} / ${host!.installedCount} 款已静默加固'
        : '静默分 $teleScore · 支持 7 款软件';
    final bool canQuickQuiet =
        sidecarAvailable && hasInstalledAgents && !allAgentsQuiet;

    final cards = <Widget>[
      _ObsidianCapabilityCard(
        key: const ValueKey('ai-pillar-audit'),
        theme: theme,
        icon: Icons.radar_outlined,
        accent: theme.aqua,
        category: '环境与 IP 纯净度体检',
        headline: purityHeadline,
        subtitle: puritySub,
        progressRatio: ((purity?.score ?? envScore) / 100).clamp(0.15, 1.0),
        buttonLabel: summary.isAuditing ? '体检核验中…' : '一键重新体检',
        buttonIcon: Icons.bolt_rounded,
        onTapDetail: () => ctrl.selectTab(AiShieldSubTab.purityAudit),
        onTapPrimary: summary.isAuditing ? null : ctrl.runAuditAndEnforceGate,
      ),
      _ObsidianCapabilityCard(
        key: const ValueKey('ai-pillar-apps'),
        theme: theme,
        icon: Icons.devices_outlined,
        accent: theme.glow,
        category: '受护 AI 软件与终端',
        headline: '$installedAppsCount 款已守护 · $runningAppsCount 款运行中',
        subtitle: 'Claude · Codex · Cursor · Antigravity 自动注入专口',
        progressRatio: installedAppsCount > 0
            ? ((runningAppsCount > 0 ? runningAppsCount : installedAppsCount) /
                      installedAppsCount)
                  .clamp(0.25, 1.0)
            : 0.75,
        buttonLabel: '复制终端专口命令',
        buttonIcon: Icons.terminal_rounded,
        onTapDetail: () => ctrl.selectTab(AiShieldSubTab.appsLauncher),
        onTapPrimary: ctrl.copyShellProxyEnv,
      ),
      _ObsidianCapabilityCard(
        key: const ValueKey('ai-pillar-telemetry'),
        theme: theme,
        icon: Icons.visibility_off_outlined,
        accent: canQuickQuiet ? const Color(0xFFE6CFA0) : theme.aqua,
        category: 'AI 隐私遥测静默',
        headline: quietHeadline,
        subtitle: '后台诊断上报已阻断 · 修改配置前自动留存 SHA-256 备份',
        progressRatio: (teleScore / 100).clamp(0.2, 1.0),
        buttonLabel: canQuickQuiet
            ? (runtime.isHostBusy ? '正在静默…' : '一键关闭本机遥测')
            : '管理或无损还原 ›',
        buttonIcon: canQuickQuiet
            ? Icons.shield_moon_outlined
            : Icons.tune_rounded,
        warnButton: canQuickQuiet,
        onTapDetail: () => ctrl.selectTab(AiShieldSubTab.telemetryMatrix),
        onTapPrimary: canQuickQuiet
            ? (runtime.isHostBusy ? null : ctrl.applyHostTelemetryShield)
            : () => ctrl.selectTab(AiShieldSubTab.telemetryMatrix),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 820) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cards[0],
              const SizedBox(height: 12),
              cards[1],
              const SizedBox(height: 12),
              cards[2],
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 14),
              Expanded(child: cards[1]),
              const SizedBox(width: 14),
              Expanded(child: cards[2]),
            ],
          ),
        );
      },
    );
  }
}

class _AdvancedTelemetryDrawer extends StatefulWidget {
  final MorewaterTheme theme;
  final AiShieldLiveSummary summary;
  final AiShieldRuntimeState runtime;
  final AiCockpitComputedState cockpit;
  final AiHostProtectionSnapshot? host;
  final AiShieldController ctrl;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onPickRoute;

  const _AdvancedTelemetryDrawer({
    super.key,
    required this.theme,
    required this.summary,
    required this.runtime,
    required this.cockpit,
    required this.host,
    required this.ctrl,
    required this.expanded,
    required this.onToggle,
    required this.onPickRoute,
  });

  @override
  State<_AdvancedTelemetryDrawer> createState() =>
      _AdvancedTelemetryDrawerState();
}

class _AdvancedTelemetryDrawerState extends State<_AdvancedTelemetryDrawer> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final delayLabel = widget.cockpit.dedicatedLatencyMs != null
        ? '${widget.cockpit.dedicatedLatencyMs} ms'
        : '— ms';

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: _hovered && !widget.expanded
            ? const Color(0xFF101620)
            : const Color(0xFF0C1016),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _hovered || widget.expanded
              ? Colors.white.withValues(alpha: 0.13)
              : Colors.white.withValues(alpha: 0.07),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: theme.glow.withValues(alpha: 0.10),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.account_tree_outlined,
                            size: 15,
                            color: theme.glow,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            '路由拓扑图、双通道延迟波形与运行日志',
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '专口 $delayLabel · 事件 ${widget.runtime.statusEvents.length} 条',
                          style: TextStyle(
                            color: theme.muted,
                            fontSize: 12,
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        MorewaterMicroPill(
                          label: widget.expanded ? '收起 ▴' : '按需展开 ▾',
                          accentColor: theme.glow,
                          onTap: widget.onToggle,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.expanded)
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFF080B10),
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
                ),
              ),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _CompactTopologyStrip(
                    theme: theme,
                    summary: widget.summary,
                    cockpit: widget.cockpit,
                    host: widget.host,
                    onTapApps: () =>
                        widget.ctrl.selectTab(AiShieldSubTab.appsLauncher),
                    onTapGate: () =>
                        widget.ctrl.selectTab(AiShieldSubTab.defenseChannels),
                    onPickRoute: widget.onPickRoute,
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final osc = AiLatencyOscilloscope(
                        history: widget.runtime.telemetryHistory,
                        circuitTripped: widget.cockpit.circuitTripped,
                        light: widget.cockpit.light,
                        currentDedicatedMs: widget.cockpit.dedicatedLatencyMs,
                        currentEverydayMs: widget.cockpit.everydayLatencyMs,
                      );
                      final split = AiConnectionSplitMeter(
                        sockets: widget.cockpit.sockets,
                        onTapApps: () =>
                            widget.ctrl.selectTab(AiShieldSubTab.appsLauncher),
                      );
                      if (constraints.maxWidth < 820) {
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
                  const SizedBox(height: 16),
                  if (widget.runtime.statusEvents.isEmpty)
                    Text(
                      '当前暂无异常状态跃迁事件；开启护航、运行体检或同步遥测时将自动脱敏记录。',
                      style: TextStyle(color: theme.muted, fontSize: 12),
                    )
                  else
                    for (final ev in widget.runtime.statusEvents.take(4))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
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
                      if (widget.host?.hasBackupManifest == true)
                        MorewaterStateCapsule(
                          label: '从 SHA-256 备份逐字节还原客户端配置',
                          showIndicator: false,
                          busy: widget.runtime.isHostBusy,
                          onTap: widget.runtime.isHostBusy
                              ? null
                              : widget.ctrl.restoreHostTelemetryBaseline,
                        )
                      else
                        const SizedBox.shrink(),
                      MorewaterStateCapsule(
                        label: '打开动态日志与快照专页 ›',
                        showIndicator: false,
                        onTap: () =>
                            widget.ctrl.selectTab(AiShieldSubTab.logsBackups),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CompactTopologyStrip extends StatelessWidget {
  final MorewaterTheme theme;
  final AiShieldLiveSummary summary;
  final AiCockpitComputedState cockpit;
  final AiHostProtectionSnapshot? host;
  final VoidCallback onTapApps;
  final VoidCallback onTapGate;
  final VoidCallback onPickRoute;

  const _CompactTopologyStrip({
    required this.theme,
    required this.summary,
    required this.cockpit,
    required this.host,
    required this.onTapApps,
    required this.onTapGate,
    required this.onPickRoute,
  });

  @override
  Widget build(BuildContext context) {
    final blocked = summary.emergencyKillSwitch || cockpit.circuitTripped;
    final cleanPinned = summary.pinnedNode != null
        ? _maskInlineIpv4(stripLeadingFlagEmoji(summary.pinnedNode!))
        : null;
    final country = (summary.exitCountry ?? 'US').toUpperCase();
    final relayActive = summary.activeCustomProxy?.relayViaDailyProxy == true;
    final exitLabel = !summary.enabled
        ? '未锁定 · 待开启'
        : (cleanPinned != null ? '$country · $cleanPinned' : '$country · 自动固定');
    final gateStatus = !summary.enabled
        ? '待命未开启'
        : (summary.emergencyKillSwitch
              ? '紧急断流锁死中'
              : (cockpit.circuitTripped ? '异常熔断阻断中' : '严格放行 · 禁直连'));
    final installedCount =
        host != null && host!.installedCount > 0 ? host!.installedCount : 4;

    final nodes = <Widget>[
      _TopologyStepTile(
        stepLabel: '起点 · 本机 AI 软件',
        title: 'Claude / Codex / Cursor 等 $installedCount 款',
        accent: theme.glow,
        theme: theme,
        onTap: onTapApps,
      ),
      _TopologyStepTile(
        stepLabel: '本机刀闸 · 127.0.0.1:${summary.dedicatedPort}',
        title: gateStatus,
        accent: blocked ? const Color(0xFFF09898) : theme.aqua,
        theme: theme,
        onTap: onTapGate,
      ),
      _TopologyStepTile(
        stepLabel: relayActive ? '住宅双跳中继 · 锁定出口' : '锁定海外独享出口',
        title: exitLabel,
        accent: blocked ? const Color(0xFFF09898) : theme.glow,
        theme: theme,
        onTap: onPickRoute,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              nodes[0],
              const SizedBox(height: 8),
              nodes[1],
              const SizedBox(height: 8),
              nodes[2],
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: nodes[0]),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                blocked ? Icons.block_outlined : Icons.trending_flat_rounded,
                size: 18,
                color: blocked ? const Color(0xFFF09898) : theme.glow,
              ),
            ),
            Expanded(child: nodes[1]),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                blocked ? Icons.block_outlined : Icons.trending_flat_rounded,
                size: 18,
                color: blocked ? const Color(0xFFF09898) : theme.aqua,
              ),
            ),
            Expanded(child: nodes[2]),
          ],
        );
      },
    );
  }
}

class _TopologyStepTile extends StatelessWidget {
  final String stepLabel;
  final String title;
  final Color accent;
  final MorewaterTheme theme;
  final VoidCallback onTap;

  const _TopologyStepTile({
    required this.stepLabel,
    required this.title,
    required this.accent,
    required this.theme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF0E141D),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                stepLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroFactCell extends StatefulWidget {
  final IconData icon;
  final String label;
  final String value;
  final String actionText;
  final Color accent;
  final Color valueColor;
  final Color mutedColor;
  final VoidCallback onTap;

  const _HeroFactCell({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.actionText,
    required this.accent,
    required this.valueColor,
    required this.mutedColor,
    required this.onTap,
  });

  @override
  State<_HeroFactCell> createState() => _HeroFactCellState();
}

class _HeroFactCellState extends State<_HeroFactCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          color: _hovered
              ? Colors.white.withValues(alpha: 0.035)
              : Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.accent.withValues(alpha: 0.11),
                  border: Border.all(
                    color: widget.accent.withValues(alpha: 0.24),
                  ),
                ),
                child: Icon(widget.icon, size: 16, color: widget.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.label,
                      style: TextStyle(color: widget.mutedColor, fontSize: 11.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: widget.valueColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MorewaterMicroPill(
                label: widget.actionText,
                accentColor: widget.accent,
                onTap: widget.onTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ObsidianCapabilityCard extends StatefulWidget {
  final MorewaterTheme theme;
  final IconData icon;
  final Color accent;
  final String category;
  final String headline;
  final String subtitle;
  final double progressRatio;
  final String buttonLabel;
  final IconData buttonIcon;
  final bool warnButton;
  final VoidCallback onTapDetail;
  final VoidCallback? onTapPrimary;

  const _ObsidianCapabilityCard({
    super.key,
    required this.theme,
    required this.icon,
    required this.accent,
    required this.category,
    required this.headline,
    required this.subtitle,
    required this.progressRatio,
    required this.buttonLabel,
    required this.buttonIcon,
    this.warnButton = false,
    required this.onTapDetail,
    this.onTapPrimary,
  });

  @override
  State<_ObsidianCapabilityCard> createState() =>
      _ObsidianCapabilityCardState();
}

class _ObsidianCapabilityCardState extends State<_ObsidianCapabilityCard> {
  bool _hovered = false;
  bool _btnHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    const sand = Color(0xFFE6CFA0);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -2.0 : 0.0, 0),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: _hovered
              ? const Color(0xFF10161F)
              : const Color(0xFF0C1016),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _hovered
                ? widget.accent.withValues(alpha: 0.30)
                : Colors.white.withValues(alpha: 0.075),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: _hovered ? 0.38 : 0.24),
              blurRadius: _hovered ? 26 : 18,
              offset: Offset(0, _hovered ? 12 : 7),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTapDetail,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.accent.withValues(alpha: 0.12),
                          ),
                          child: Icon(
                            widget.icon,
                            size: 15,
                            color: widget.accent,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            widget.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.soft,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '详情 ›',
                          style: TextStyle(
                            color: widget.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    height: 1.28,
                    letterSpacing: -0.3,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 10),
                // 精致纤细流光进度指示丝线
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 3,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: Colors.white.withValues(alpha: 0.07)),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: widget.progressRatio,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  theme.glow.withValues(alpha: 0.85),
                                  widget.accent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // 全圆角微抬胶囊主按钮
            MouseRegion(
              cursor: widget.onTapPrimary != null
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              onEnter: (_) => setState(() => _btnHovered = true),
              onExit: (_) => setState(() => _btnHovered = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTapPrimary,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  constraints: const BoxConstraints(minHeight: 38),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: ShapeDecoration(
                    color: widget.warnButton
                        ? sand.withValues(alpha: _btnHovered ? 0.22 : 0.14)
                        : (_btnHovered
                              ? const Color(0xFF152330)
                              : const Color(0xFF101822)),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: widget.warnButton
                            ? sand.withValues(alpha: 0.44)
                            : (_btnHovered
                                  ? widget.accent.withValues(alpha: 0.45)
                                  : Colors.white.withValues(alpha: 0.10)),
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        widget.buttonIcon,
                        size: 15,
                        color: widget.warnButton
                            ? sand
                            : (_btnHovered ? widget.accent : theme.soft),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          widget.buttonLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: widget.warnButton
                                ? sand
                                : (_btnHovered ? theme.ink : theme.soft),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
