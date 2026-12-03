import 'dart:async';
import 'dart:ui' as ui;

import 'package:fl_clash/custom/ai_shield/ai_shield_compiler.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_custom_proxy.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_models.dart';
import 'package:fl_clash/custom/ai_shield/ai_shield_provider.dart';
import 'package:fl_clash/custom/ai_shield/widgets/ai_quick_guide_drawer.dart'
    show stripLeadingFlagEmoji;
import 'package:fl_clash/custom/beginner_home.dart';
import 'package:fl_clash/custom/morewater_theme.dart';
import 'package:fl_clash/custom/smart_proxy/smart_proxy.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AiProxyReplaceTab {
  customProxy('粘贴家宽 / 单节点'),
  subscriptionNodes('从订阅挑节点'),
  importSubscription('导入新订阅顶替');

  final String label;
  const AiProxyReplaceTab(this.label);
}

/// 打开三合一「更换 / 导入 AI 代理」人性化抽屉（支持独立家宽账密/单节点直贴、跨订阅挑节点、新订阅一步顶替）。
Future<void> showAiProxyReplaceSheet(
  BuildContext context,
  WidgetRef ref, {
  AiProxyReplaceTab? initialTab,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) => AiProxyReplaceSheet(initialTab: initialTab),
  );
}

/// 供非 Widget `Ref`（如 `AiShieldController.executeQuickAction`）拉起换代理抽屉。
Future<void> showAiProxyReplaceSheetFromRef(
  BuildContext context,
  Ref ref, {
  AiProxyReplaceTab? initialTab,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) => AiProxyReplaceSheet(initialTab: initialTab),
  );
}

class AiProxyReplaceSheet extends ConsumerStatefulWidget {
  final AiProxyReplaceTab? initialTab;

  const AiProxyReplaceSheet({super.key, this.initialTab});

  @override
  ConsumerState<AiProxyReplaceSheet> createState() =>
      _AiProxyReplaceSheetState();
}

class _AiProxyReplaceSheetState extends ConsumerState<AiProxyReplaceSheet> {
  late AiProxyReplaceTab _activeTab;

  // --- Mode 1: Custom Residential / Single Proxy State ---
  bool _useStructuredFields = false;
  bool _obscurePass = true;
  bool _replaceCurrentCustom = true;
  final TextEditingController _pasteCtrl = TextEditingController();
  final TextEditingController _remarkCtrl = TextEditingController();
  final TextEditingController _hostCtrl = TextEditingController();
  final TextEditingController _portCtrl = TextEditingController();
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  String _shorthandProtocol = 'socks5';
  String? _manualCountryOverride;
  bool? _relayOverride;
  bool _submittingCustom = false;
  String? _customFeedbackMsg;
  bool _customFeedbackOk = false;
  AiCustomProxyEntry? _lastFailedCustomEntry;
  String? _sessionDraftEntryId;
  bool _showAdvancedMeta = false;
  String? _clipboardDetectedCountry;
  String? _clipboardDetectedRaw;

  // --- Mode 2: Cross-Subscription Node Picker State ---
  int? _browsingProfileId;
  String _nodeCountryFilter = 'ALL';
  String _nodeSearchQuery = '';
  bool _testingNodes = false;

  // --- Mode 3: Import New Subscription State ---
  final TextEditingController _subUrlCtrl = TextEditingController();
  bool _submittingSub = false;
  String? _subFeedbackMsg;
  bool _subFeedbackOk = false;

  List<Profile> _realProfilesOf(List<Profile> profiles) =>
      profiles.where((p) => p.label != 'AI 独立代理底座').toList();

  @override
  void initState() {
    super.initState();
    final realProfiles = _realProfilesOf(ref.read(profilesProvider));
    final currentId = ref.read(currentProfileIdProvider);
    final hasCurrentInReal =
        currentId != null && realProfiles.any((p) => p.id == currentId);
    _browsingProfileId = hasCurrentInReal
        ? currentId
        : (realProfiles.isNotEmpty ? realProfiles.first.id : null);

    if (widget.initialTab != null) {
      _activeTab = widget.initialTab!;
    } else {
      final summary = ref.read(aiShieldLiveSummaryProvider);
      final currentCandidates = ref
          .read(beginnerHomeControllerProvider)
          .laneAllCandidates()
          .where((c) => isAiSupportedRegion(c.countryCode) != false)
          .toList();
      if (summary.isCustomProxy ||
          realProfiles.isEmpty ||
          currentCandidates.isEmpty) {
        _activeTab = AiProxyReplaceTab.customProxy;
      } else {
        _activeTab = AiProxyReplaceTab.subscriptionNodes;
      }
    }
    unawaited(_probeClipboardSilently(hasRealSub: realProfiles.isNotEmpty));
  }

  Future<void> _probeClipboardSilently({required bool hasRealSub}) async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = data?.text?.trim() ?? '';
      if (raw.isEmpty || raw.length > 1024 || !mounted) return;
      final res = parseAiCustomProxyInput(
        raw,
        hasSubscriptionRelayAvailable: hasRealSub,
      );
      if (res.kind == AiParsedInputKind.customProxy &&
          res.entry != null &&
          mounted) {
        setState(() {
          _clipboardDetectedCountry = res.entry!.countryCode.toUpperCase();
          _clipboardDetectedRaw = raw;
          if (widget.initialTab == null) {
            _activeTab = AiProxyReplaceTab.customProxy;
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _pasteCtrl.dispose();
    _remarkCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _subUrlCtrl.dispose();
    super.dispose();
  }

  String? _targetReplaceId(AiShieldLiveSummary summary) {
    if (_sessionDraftEntryId != null) return _sessionDraftEntryId;
    if (_replaceCurrentCustom && summary.activeCustomProxy != null) {
      return summary.activeCustomProxy!.id;
    }
    return null;
  }

  AiCustomProxyParseResult _computeCurrentParse({
    required AiShieldConfig cfg,
    required AiShieldLiveSummary summary,
    required PatchClashConfig patchCfg,
    required bool hasRealSubscriptionRelay,
  }) {
    final replaceId = _targetReplaceId(summary);
    final existingNames = <String>{
      for (final e in cfg.customProxies)
        if (e.id != replaceId) e.name,
    };
    final extraPorts = <int>{
      patchCfg.port,
      patchCfg.socksPort,
      patchCfg.redirPort,
      patchCfg.tproxyPort,
    };
    final relayOverride = hasRealSubscriptionRelay ? _relayOverride : false;

    if (_useStructuredFields) {
      return buildAiCustomProxyFromFields(
        protocol: _shorthandProtocol,
        server: _hostCtrl.text,
        portText: _portCtrl.text,
        username: _userCtrl.text,
        password: _passCtrl.text,
        customName: _remarkCtrl.text,
        countryCodeOverride: _manualCountryOverride ?? 'US',
        relayViaDailyOverride: relayOverride,
        hasSubscriptionRelayAvailable: hasRealSubscriptionRelay,
        forbiddenLocalPort: cfg.dedicatedPort,
        forbiddenMixedPort: patchCfg.mixedPort,
        extraForbiddenLocalPorts: extraPorts,
        existingNames: existingNames,
        stableIdOverride: replaceId,
      );
    }
    return parseAiCustomProxyInput(
      _pasteCtrl.text,
      defaultShorthandProtocol: _shorthandProtocol,
      customNameOverride: _remarkCtrl.text,
      countryCodeOverride: _manualCountryOverride,
      relayViaDailyOverride: relayOverride,
      hasSubscriptionRelayAvailable: hasRealSubscriptionRelay,
      forbiddenLocalPort: cfg.dedicatedPort,
      forbiddenMixedPort: patchCfg.mixedPort,
      extraForbiddenLocalPorts: extraPorts,
      existingNames: existingNames,
      stableIdOverride: replaceId,
    );
  }

  Future<void> _pasteFromClipboardForCustom() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    setState(() {
      _customFeedbackMsg = null;
      if (_useStructuredFields) {
        final extracted = extractCredentialsForForm(text);
        if (extracted != null) {
          _shorthandProtocol = extracted.protocol;
          _hostCtrl.text = extracted.server;
          _portCtrl.text = extracted.port;
          _userCtrl.text = extracted.username;
          _passCtrl.text = extracted.password;
        } else {
          _pasteCtrl.text = text;
          _useStructuredFields = false;
        }
      } else {
        _pasteCtrl.text = text;
      }
    });
  }

  Future<void> _pasteFromClipboard(TextEditingController target) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    setState(() {
      target.text = text;
      _subFeedbackMsg = null;
    });
  }

  Future<void> _handleApplyCustomProxy(
    AiCustomProxyEntry entry, {
    String? explicitReplaceId,
  }) async {
    if (_submittingCustom) return;
    final summary = ref.read(aiShieldLiveSummaryProvider);
    final replaceId = explicitReplaceId ?? _targetReplaceId(summary);
    setState(() {
      _submittingCustom = true;
      _customFeedbackMsg = null;
      _lastFailedCustomEntry = null;
    });
    final ctrl = ref.read(aiShieldControllerProvider);
    final res = await ctrl.upsertAndActivateCustomProxy(
      entry,
      context: context,
      replaceEntryId: replaceId,
    );
    if (!mounted) return;
    setState(() {
      _submittingCustom = false;
      _customFeedbackOk = res.ok;
      _customFeedbackMsg = res.message;
      if (res.entry != null) {
        _sessionDraftEntryId = res.entry!.id;
      }
      if (!res.ok && res.entry != null) {
        _lastFailedCustomEntry = res.entry;
      }
    });
    if (res.ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleFlipRelayAndRetry(
    String entryId,
    bool nextRelay,
  ) async {
    if (_submittingCustom) return;
    setState(() {
      _submittingCustom = true;
      _relayOverride = nextRelay;
      _customFeedbackMsg = nextRelay
          ? '正在切换为「日常梯子前置中转」并重新测速…'
          : '正在切换为「本机直接连接」并重新测速…';
    });
    final res = await ref
        .read(aiShieldControllerProvider)
        .toggleCustomProxyRelay(entryId, nextRelay, context: context);
    if (!mounted) return;
    final refreshed = ref
        .read(aiShieldConfigProvider)
        .customProxies
        .where((e) => e.id == entryId)
        .firstOrNull;
    setState(() {
      _submittingCustom = false;
      _customFeedbackOk = res.ok;
      _customFeedbackMsg = res.message;
      _lastFailedCustomEntry = res.ok ? null : refreshed;
    });
    if (res.ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleBatchTestNodes(
    List<SmartProxyCandidate> candidates,
  ) async {
    if (_testingNodes || candidates.isEmpty) return;
    setState(() => _testingNodes = true);
    try {
      final core = ref.read(aiShieldCoreProvider);
      final proxiesNotifier = ref.read(proxiesActionProvider.notifier);
      final batch = candidates.take(12).toList();
      await Future.wait(
        batch.map((c) async {
          try {
            final d = await core.getDelay(kAiShieldHealthUrl, c.proxyName);
            if (mounted) {
              proxiesNotifier.setDelay(d);
            }
          } catch (_) {}
        }),
      );
    } finally {
      if (mounted) setState(() => _testingNodes = false);
    }
  }

  Future<void> _handleImportSubscription(String url) async {
    if (_submittingSub) return;
    setState(() {
      _submittingSub = true;
      _subFeedbackMsg = null;
    });
    final res = await ref
        .read(aiShieldControllerProvider)
        .importSubscriptionAndTakeoverAi(url, context: context);
    if (!mounted) return;
    setState(() {
      _submittingSub = false;
      _subFeedbackOk = res.ok;
      _subFeedbackMsg = res.message;
      if (res.profile != null) {
        _browsingProfileId = res.profile!.id;
      }
    });
    if (res.ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = MorewaterTheme.of(context);
    final summary = ref.watch(aiShieldLiveSummaryProvider);
    final cfg = ref.watch(aiShieldConfigProvider);
    final patchCfg = ref.watch(patchClashConfigProvider);
    final allProfiles = ref.watch(profilesProvider);
    final realProfiles = _realProfilesOf(allProfiles);
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenH = MediaQuery.sizeOf(context).height;
    final compactHeight = screenH < 660;
    final isBroken = summary.status == AiShieldChannelStatus.circuitBroken;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          compactHeight ? 8 : 18,
          16,
          (compactHeight ? 8 : 16) + viewInsets.bottom,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680, maxHeight: 640),
            child: Container(
              padding: EdgeInsets.all(compactHeight ? 16 : 22),
              decoration: BoxDecoration(
                gradient: theme.isDark
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF0B202B),
                          Color(0xFF06141C),
                          Color(0xFF040C12),
                        ],
                        stops: [0.0, 0.56, 1.0],
                      )
                    : null,
                color: theme.isDark ? null : theme.backgroundAlt,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: theme.glow.withValues(alpha: 0.28),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: theme.isDark ? 0.72 : 0.16,
                    ),
                    blurRadius: 48,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Clean Non-Wrapping Header: Title Left, Segmented + Close Orb Right
                  LayoutBuilder(
                    builder: (context, headerConstraints) {
                      final narrowHeader = headerConstraints.maxWidth < 540;
                      final titleWidget = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MorewaterShieldGlyph(
                            size: 21,
                            color: isBroken ? theme.sand : theme.glow,
                            active: true,
                          ),
                          const SizedBox(width: 9),
                          Flexible(
                            child: Text(
                              summary.emergencyKillSwitch
                                  ? '断网保护生效中 · 可恢复原代理或换新代理'
                                  : (isBroken
                                        ? '原代理已失效 · 一键更换可用 AI 代理'
                                        : '更换 AI 专属代理'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.ink,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      );

                      final tabTrack = Container(
                        padding: const EdgeInsets.all(3),
                        decoration: ShapeDecoration(
                          color: theme.isDark
                              ? const Color(0xFF040D13)
                              : theme.panelDeep,
                          shape: StadiumBorder(
                            side: BorderSide(color: theme.line),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final tab in AiProxyReplaceTab.values)
                              InkWell(
                                key: ValueKey('ai-replace-tab-${tab.name}'),
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(() => _activeTab = tab),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 11,
                                  ),
                                  decoration: ShapeDecoration(
                                    color: _activeTab == tab
                                        ? (theme.isDark
                                              ? const Color(0xFF0F2B37)
                                              : theme.panelActive)
                                        : Colors.transparent,
                                    shape: StadiumBorder(
                                      side: BorderSide(
                                        color: _activeTab == tab
                                            ? theme.glow.withValues(alpha: 0.54)
                                            : Colors.transparent,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    switch (tab) {
                                      AiProxyReplaceTab.customProxy => '粘贴新家宽',
                                      AiProxyReplaceTab.subscriptionNodes =>
                                        '选订阅节点',
                                      AiProxyReplaceTab.importSubscription =>
                                        '导入新订阅',
                                    },
                                    style: TextStyle(
                                      color: _activeTab == tab
                                          ? theme.glow
                                          : theme.muted,
                                      fontSize: 11.5,
                                      fontWeight: _activeTab == tab
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );

                      final closeBtn = InkWell(
                        key: const ValueKey('ai-replace-sheet-close'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: theme.isDark
                                ? const Color(0xFF050F16)
                                : theme.panelDeep,
                            border: Border.all(color: theme.line),
                          ),
                          child: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: theme.soft,
                          ),
                        ),
                      );

                      if (narrowHeader) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: titleWidget),
                                const SizedBox(width: 8),
                                closeBtn,
                              ],
                            ),
                            const SizedBox(height: 10),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: tabTrack,
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: titleWidget),
                          const SizedBox(width: 12),
                          tabTrack,
                          const SizedBox(width: 10),
                          closeBtn,
                        ],
                      );
                    },
                  ),
                  SizedBox(height: compactHeight ? 12 : 16),

                  // Body Content
                  Expanded(
                    child: switch (_activeTab) {
                      AiProxyReplaceTab.customProxy => _buildCustomProxyTab(
                        theme: theme,
                        cfg: cfg,
                        summary: summary,
                        patchCfg: patchCfg,
                        realProfiles: realProfiles,
                        compactHeight: compactHeight,
                      ),
                      AiProxyReplaceTab.subscriptionNodes =>
                        _buildSubscriptionNodesTab(
                          theme: theme,
                          cfg: cfg,
                          summary: summary,
                          realProfiles: realProfiles,
                        ),
                      AiProxyReplaceTab.importSubscription =>
                        _buildImportSubscriptionTab(
                          theme: theme,
                          cfg: cfg,
                          patchCfg: patchCfg,
                          hasRealSubscriptionRelay: realProfiles.isNotEmpty,
                        ),
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomProxyTab({
    required MorewaterTheme theme,
    required AiShieldConfig cfg,
    required AiShieldLiveSummary summary,
    required PatchClashConfig patchCfg,
    required List<Profile> realProfiles,
    required bool compactHeight,
  }) {
    final hasRealSubscriptionRelay = realProfiles.isNotEmpty;
    final hasInput = _useStructuredFields
        ? (_hostCtrl.text.trim().isNotEmpty || _portCtrl.text.trim().isNotEmpty)
        : _pasteCtrl.text.trim().isNotEmpty;
    final parsed = hasInput
        ? _computeCurrentParse(
            cfg: cfg,
            summary: summary,
            patchCfg: patchCfg,
            hasRealSubscriptionRelay: hasRealSubscriptionRelay,
          )
        : null;
    final parsedEntry = parsed?.entry;
    final activeCountryBadge =
        _manualCountryOverride ?? parsed?.inferredCountryCode ?? 'US';
    final effectiveRelay = hasRealSubscriptionRelay
        ? (_relayOverride ??
              parsedEntry?.relayViaDailyProxy ??
              (_shorthandProtocol == 'socks5' ||
                  _shorthandProtocol == 'http' ||
                  _shorthandProtocol == 'https'))
        : false;
    final activeExistingCustom = summary.activeCustomProxy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Scrollable Primary Composer + Quiet Secondary History
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              // 1. PRIMARY FOCUS: Single Unified Composer Chamber (Zero Box-Soup!)
              Container(
                decoration: BoxDecoration(
                  color: theme.isDark
                      ? const Color(0xFF040D13)
                      : theme.panelDeep,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: theme.glow.withValues(alpha: 0.34),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Chamber Top Bar: Mode Label / Form Toggle + Clipboard Pill
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 12, 4),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '新代理地址或账密串',
                                style: TextStyle(
                                  color: theme.soft,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(
                                  () => _useStructuredFields =
                                      !_useStructuredFields,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    _useStructuredFields
                                        ? '切换回整段粘贴 ›'
                                        : '改用分栏填写 ›',
                                    style: TextStyle(
                                      color: theme.muted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          MorewaterStateCapsule(
                            label: _clipboardDetectedCountry != null &&
                                    _pasteCtrl.text.trim().isEmpty
                                ? '填入剪贴板识别的 $_clipboardDetectedCountry 家宽'
                                : '粘贴剪贴板',
                            tone: _clipboardDetectedCountry != null &&
                                    _pasteCtrl.text.trim().isEmpty
                                ? MorewaterCapsuleTone.active
                                : MorewaterCapsuleTone.idle,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 4,
                            ),
                            onTap: () {
                              if (_clipboardDetectedRaw != null &&
                                  _pasteCtrl.text.trim().isEmpty &&
                                  !_useStructuredFields) {
                                setState(() {
                                  _pasteCtrl.text = _clipboardDetectedRaw!;
                                  _customFeedbackMsg = null;
                                });
                              } else {
                                unawaited(_pasteFromClipboardForCustom());
                              }
                            },
                          ),
                        ],
                      ),
                    ),

                    // Borderless / Clean Input Region inside Chamber
                    if (!_useStructuredFields)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                        child: TextField(
                          key: const ValueKey('ai-custom-proxy-paste-input'),
                          controller: _pasteCtrl,
                          minLines: compactHeight ? 2 : 3,
                          maxLines: 3,
                          onChanged: (_) =>
                              setState(() => _customFeedbackMsg = null),
                          style: TextStyle(
                            color: theme.ink,
                            fontSize: 13,
                            height: 1.45,
                            fontFamily: 'monospace',
                          ),
                          decoration: InputDecoration(
                            hintText:
                                '直接粘贴 IP:端口:账号:密码，或 socks5:// / http:// / vless:// / hy2:// 链接',
                            hintStyle: TextStyle(
                              color: theme.muted.withValues(alpha: 0.65),
                              fontSize: 12,
                            ),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                for (final proto in const [
                                  ('socks5', 'Socks5 家宽'),
                                  ('http', 'HTTP'),
                                  ('https', 'HTTPS'),
                                ]) ...[
                                  if (proto.$1 != 'socks5')
                                    const SizedBox(width: 6),
                                  _miniSegmentPill(
                                    theme: theme,
                                    active: _shorthandProtocol == proto.$1,
                                    label: proto.$2,
                                    onTap: () => setState(
                                      () => _shorthandProtocol = proto.$1,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  flex: 7,
                                  child: SizedBox(
                                    height: 36,
                                    child: TextField(
                                      key: const ValueKey('ai-custom-host-input'),
                                      controller: _hostCtrl,
                                      onChanged: (_) => setState(() {}),
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 12.5,
                                      ),
                                      decoration: _inputDecoration(
                                        theme,
                                        hint: '服务器 IP 或域名',
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: SizedBox(
                                    height: 36,
                                    child: TextField(
                                      key: const ValueKey('ai-custom-port-input'),
                                      controller: _portCtrl,
                                      keyboardType: TextInputType.number,
                                      onChanged: (_) => setState(() {}),
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 12.5,
                                      ),
                                      decoration: _inputDecoration(
                                        theme,
                                        hint: '端口',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 36,
                                    child: TextField(
                                      key: const ValueKey('ai-custom-user-input'),
                                      controller: _userCtrl,
                                      onChanged: (_) => setState(() {}),
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 12.5,
                                      ),
                                      decoration: _inputDecoration(
                                        theme,
                                        hint: '账号（无认证留空）',
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: SizedBox(
                                    height: 36,
                                    child: TextField(
                                      key: const ValueKey('ai-custom-pass-input'),
                                      controller: _passCtrl,
                                      obscureText: _obscurePass,
                                      onChanged: (_) => setState(() {}),
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 12.5,
                                      ),
                                      decoration: _inputDecoration(
                                        theme,
                                        hint: '密码（无认证留空）',
                                        suffixIcon: IconButton(
                                          padding: EdgeInsets.zero,
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => setState(
                                            () => _obscurePass = !_obscurePass,
                                          ),
                                          icon: Icon(
                                            _obscurePass
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                            size: 15,
                                            color: theme.muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                    // Integrated Chamber Footer Strip: Parsed Status Left + 2-Hop Relay Capsule Right
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: theme.isDark
                            ? const Color(0xFF091A23).withValues(alpha: 0.72)
                            : theme.panel,
                        border: Border(
                          top: BorderSide(
                            color: theme.line.withValues(alpha: 0.55),
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (parsed?.kind ==
                                      AiParsedInputKind.subscriptionUrl &&
                                  parsed?.subscriptionUrl != null)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '识别到整份机场订阅链接：',
                                        style: TextStyle(
                                          color: theme.sand,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    MorewaterStateCapsule(
                                      key: const ValueKey(
                                        'ai-smart-redirect-import-sub',
                                      ),
                                      label: '作为新订阅导入接管 ›',
                                      tone: MorewaterCapsuleTone.warn,
                                      onTap: _submittingSub
                                          ? null
                                          : () => _handleImportSubscription(
                                                parsed!.subscriptionUrl!,
                                              ),
                                    ),
                                  ],
                                )
                              else if (parsed?.kind ==
                                      AiParsedInputKind.invalid &&
                                  parsed?.errorMessage != null)
                                Text(
                                  parsed!.errorMessage!,
                                  style: const TextStyle(
                                    color: Color(0xFFFF9B9B),
                                    fontSize: 11.5,
                                  ),
                                )
                              else if (parsedEntry != null)
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '● 已识别：${protocolDisplayLabel(parsedEntry.protocol)} · ${parsedEntry.endpointHint} · ${parsedEntry.name}',
                                      style: TextStyle(
                                        color: theme.aqua,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => setState(
                                        () => _showAdvancedMeta =
                                            !_showAdvancedMeta,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 2,
                                        ),
                                        child: Text(
                                          _showAdvancedMeta
                                              ? '收起微调 ▴'
                                              : '微调地区/协议 ▾',
                                          style: TextStyle(
                                            color: theme.muted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              else
                                Text(
                                  '○ 粘贴后将自动识别协议与地区，全程隐藏明文 IP',
                                  style: TextStyle(
                                    color: theme.muted,
                                    fontSize: 11.5,
                                  ),
                                ),

                              MorewaterHoverPopover(
                                title: '两跳链式出海（推荐开启）',
                                message: !hasRealSubscriptionRelay
                                    ? '当前尚未导入日常梯子订阅，将由本机直接连接该代理。'
                                    : '开启后流量走「日常梯子 → 你的静态家宽 → AI 官网」，解决国内宽带无法直连海外纯 Socks5/HTTP 家宽的问题。',
                                child: MorewaterStateCapsule(
                                  key: const ValueKey('ai-custom-relay-switch'),
                                  label: effectiveRelay
                                      ? '经日常梯子两跳中转'
                                      : '本机直接连接',
                                  tone: effectiveRelay
                                      ? MorewaterCapsuleTone.active
                                      : MorewaterCapsuleTone.idle,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  onTap: hasRealSubscriptionRelay
                                      ? () => setState(
                                            () => _relayOverride =
                                                !effectiveRelay,
                                          )
                                      : null,
                                ),
                              ),
                            ],
                          ),

                          if (_showAdvancedMeta) ...[
                            const SizedBox(height: 10),
                            if (!_useStructuredFields &&
                                !_pasteCtrl.text.contains('://')) ...[
                              Row(
                                children: [
                                  Text(
                                    '简写协议：',
                                    style: TextStyle(
                                      color: theme.muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  _miniSegmentPill(
                                    theme: theme,
                                    active: _shorthandProtocol == 'socks5',
                                    label: 'Socks5 家宽',
                                    onTap: () => setState(
                                      () => _shorthandProtocol = 'socks5',
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  _miniSegmentPill(
                                    theme: theme,
                                    active: _shorthandProtocol == 'http',
                                    label: 'HTTP',
                                    onTap: () => setState(
                                      () => _shorthandProtocol = 'http',
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: SizedBox(
                                    height: 32,
                                    child: TextField(
                                      key: const ValueKey(
                                        'ai-custom-remark-input',
                                      ),
                                      controller: _remarkCtrl,
                                      onChanged: (_) => setState(() {}),
                                      style: TextStyle(
                                        color: theme.ink,
                                        fontSize: 11.5,
                                      ),
                                      decoration: _inputDecoration(
                                        theme,
                                        hint: '自定义备注名（选填）',
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 6,
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        for (final entry
                                            in kAiSupportedCountryLabels
                                                .entries)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 5,
                                            ),
                                            child: _miniSegmentPill(
                                              theme: theme,
                                              active:
                                                  activeCountryBadge ==
                                                  entry.key,
                                              label:
                                                  '${entry.key} ${entry.value}',
                                              onTap: () => setState(
                                                () => _manualCountryOverride =
                                                    entry.key,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // 2. SECONDARY ZONE: Quiet De-Boxed Hairline History Ledger
              if (cfg.customProxies.isNotEmpty) ...[
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '或直接切回已保存的家宽记录',
                        style: TextStyle(
                          color: theme.muted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (activeExistingCustom != null)
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => setState(
                            () =>
                                _replaceCurrentCustom = !_replaceCurrentCustom,
                          ),
                          child: Text(
                            _replaceCurrentCustom
                                ? '写入模式：直接顶替旧项 ▾'
                                : '写入模式：作为新项追加 ▾',
                            style: TextStyle(
                              color: theme.muted,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: theme.isDark
                        ? const Color(0xFF07151C).withValues(alpha: 0.60)
                        : theme.panel,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: theme.line),
                  ),
                  child: Column(
                    children: [
                      for (int i = 0; i < cfg.customProxies.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            color: theme.line.withValues(alpha: 0.5),
                          ),
                        _buildSavedCustomProxyRow(
                          theme: theme,
                          entry: cfg.customProxies[i],
                          isPinned:
                              summary.pinnedNode == cfg.customProxies[i].name,
                          hasRealSubscriptionRelay: hasRealSubscriptionRelay,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        // 3. STICKY BOTTOM BAR: Strictly ONE Primary Cyan CTA!
        const SizedBox(height: 12),
        if (_customFeedbackMsg != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: (_customFeedbackOk ? theme.aqua : theme.sand).withValues(
                alpha: 0.12,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (_customFeedbackOk ? theme.aqua : theme.sand).withValues(
                  alpha: 0.42,
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _customFeedbackMsg!,
                    style: TextStyle(
                      color: _customFeedbackOk ? theme.aqua : theme.sand,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_lastFailedCustomEntry != null &&
                    !_lastFailedCustomEntry!.relayViaDailyProxy &&
                    hasRealSubscriptionRelay) ...[
                  const SizedBox(width: 8),
                  MorewaterStateCapsule(
                    key: const ValueKey('ai-retry-with-relay-btn'),
                    label: '开启梯子中转重测',
                    tone: MorewaterCapsuleTone.active,
                    onTap: _submittingCustom
                        ? null
                        : () => _handleFlipRelayAndRetry(
                              _lastFailedCustomEntry!.id,
                              true,
                            ),
                  ),
                ] else if (_lastFailedCustomEntry != null &&
                    _lastFailedCustomEntry!.relayViaDailyProxy) ...[
                  const SizedBox(width: 8),
                  MorewaterStateCapsule(
                    key: const ValueKey('ai-retry-direct-btn'),
                    label: '改用本机直连重测',
                    tone: MorewaterCapsuleTone.active,
                    onTap: _submittingCustom
                        ? null
                        : () => _handleFlipRelayAndRetry(
                              _lastFailedCustomEntry!.id,
                              false,
                            ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        Container(
          padding: const EdgeInsets.only(top: 10),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: theme.line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '替换后 :${summary.dedicatedPort} 即刻生效，AI 软件免重启',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.muted, fontSize: 11.5),
                ),
              ),
              const SizedBox(width: 10),
              MorewaterStateCapsule(
                label: '取消',
                showIndicator: false,
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 8),
              MorewaterPrimaryCta(
                key: const ValueKey('ai-apply-custom-proxy-btn'),
                label: _submittingCustom
                    ? '正在测速替换…'
                    : (activeExistingCustom != null && !_replaceCurrentCustom
                          ? '测速并追加启用'
                          : '测速并立即替换'),
                busy: _submittingCustom,
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                onTap: (_submittingCustom || parsedEntry == null)
                    ? null
                    : () => _handleApplyCustomProxy(parsedEntry),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSavedCustomProxyRow({
    required MorewaterTheme theme,
    required AiCustomProxyEntry entry,
    required bool isPinned,
    required bool hasRealSubscriptionRelay,
  }) {
    final delay = ref.watch(delayProvider(proxyName: entry.name, testUrl: null));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MorewaterCountryPill(
                code: entry.countryCode.toUpperCase(),
                tone: isPinned
                    ? MorewaterCapsuleTone.active
                    : MorewaterCapsuleTone.idle,
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 290),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${protocolDisplayLabel(entry.protocol)} · ${entry.endpointHint} · ${entry.relayViaDailyProxy && hasRealSubscriptionRelay ? '两跳中转' : '直连'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: theme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (delay != null && delay > 0) ...[
                Text(
                  '$delay ms',
                  style: TextStyle(
                    color: theme.aqua,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (delay != null && delay <= 0) ...[
                const Text(
                  '超时',
                  style: TextStyle(
                    color: Color(0xFFFF9B9B),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              if (hasRealSubscriptionRelay) ...[
                MorewaterMicroPill(
                  label: entry.relayViaDailyProxy ? '中转:开' : '中转:关',
                  onTap: _submittingCustom
                      ? null
                      : () => _handleFlipRelayAndRetry(
                            entry.id,
                            !entry.relayViaDailyProxy,
                          ),
                ),
                const SizedBox(width: 6),
              ],
              if (isPinned)
                const MorewaterStateCapsule(
                  label: '当前使用',
                  tone: MorewaterCapsuleTone.aqua,
                  padding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                )
              else
                MorewaterMicroPill(
                  label: '切到此条 ›',
                  onTap: _submittingCustom
                      ? null
                      : () => _handleApplyCustomProxy(
                            entry,
                            explicitReplaceId: entry.id,
                          ),
                ),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '移除此独立代理',
                onPressed: _submittingCustom
                    ? null
                    : () => ref
                          .read(aiShieldControllerProvider)
                          .removeCustomProxy(entry.id),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 16,
                  color: theme.muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionNodesTab({
    required MorewaterTheme theme,
    required AiShieldConfig cfg,
    required AiShieldLiveSummary summary,
    required List<Profile> realProfiles,
  }) {
    final runtime = ref.watch(aiShieldRuntimeProvider);
    final currentId = ref.watch(currentProfileIdProvider);
    final effectiveProfileId =
        _browsingProfileId != null &&
            realProfiles.any((p) => p.id == _browsingProfileId)
        ? _browsingProfileId
        : (currentId != null && realProfiles.any((p) => p.id == currentId)
              ? currentId
              : (realProfiles.isNotEmpty ? realProfiles.first.id : null));

    if (realProfiles.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '当前尚未导入任何机场订阅',
              style: TextStyle(
                color: theme.ink,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '您可以直接粘贴新买的独立家宽代理，或导入一份新的机场订阅链接一步开启护航。',
              style: TextStyle(color: theme.soft, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              children: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.glow,
                    foregroundColor: const Color(0xFF041017),
                  ),
                  onPressed: () => setState(
                    () => _activeTab = AiProxyReplaceTab.customProxy,
                  ),
                  child: const Text('去粘贴独立家宽 / 单节点'),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.ink,
                    side: BorderSide(color: theme.line),
                  ),
                  onPressed: () => setState(
                    () => _activeTab = AiProxyReplaceTab.importSubscription,
                  ),
                  child: const Text('去导入新订阅链接'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    List<SmartProxyCandidate> loadedCandidates = const [];
    bool loadingOffProfile = false;
    final isCurrentProfile = effectiveProfileId == currentId;
    if (isCurrentProfile) {
      loadedCandidates = ref
          .watch(smartProxyCandidatesProvider(null))
          .where((c) => isAiSupportedRegion(c.countryCode) == true)
          .toList();
    } else if (effectiveProfileId != null) {
      final asyncOff = ref.watch(
        smartProxyProfileCandidatesProvider(effectiveProfileId),
      );
      loadingOffProfile = asyncOff.isLoading;
      loadedCandidates = (asyncOff.value ?? const <SmartProxyCandidate>[])
          .where((c) => isAiSupportedRegion(c.countryCode) == true)
          .toList();
    }

    // 按 proxyName 去重，防止「节点选择 / 自动选择 / 地区组」重复列出同一物理节点 3~5 遍！
    final customNames = cfg.customProxies.map((c) => c.name).toSet();
    final seenProxyNames = <String>{};
    final rawCandidates = <SmartProxyCandidate>[];
    for (final c in loadedCandidates) {
      if (customNames.contains(c.proxyName)) continue;
      if (seenProxyNames.add(c.proxyName)) {
        rawCandidates.add(c);
      }
    }

    bool hasIspKeyword(String s) {
      final lower = s.toLowerCase();
      return lower.contains('家宽') ||
          lower.contains('住宅') ||
          lower.contains('原生') ||
          lower.contains('静态') ||
          lower.contains('isp') ||
          lower.contains('residential');
    }

    // 智能排序：延迟健康优先 -> 家宽/ISP 优先 -> 美国优先 -> 超时死节点沉底！
    rawCandidates.sort((a, b) {
      int healthBucket(SmartProxyCandidate c) {
        if (!isCurrentProfile) return 1;
        final d = ref.read(delayProvider(proxyName: c.proxyName, testUrl: null));
        if (d != null && d > 0) return 0;
        if (d != null && d <= 0) return 2; // 超时沉底
        return 1;
      }

      final hb = healthBucket(a).compareTo(healthBucket(b));
      if (hb != 0) return hb;

      final ispCmp = (hasIspKeyword(b.proxyName) ? 1 : 0).compareTo(
        hasIspKeyword(a.proxyName) ? 1 : 0,
      );
      if (ispCmp != 0) return ispCmp;

      int countryRank(String c) => c.toUpperCase() == 'US' ? 0 : 1;
      final cr = countryRank(a.countryCode).compareTo(
        countryRank(b.countryCode),
      );
      if (cr != 0) return cr;

      if (isCurrentProfile) {
        final da =
            ref.read(delayProvider(proxyName: a.proxyName, testUrl: null)) ??
            99999;
        final db =
            ref.read(delayProvider(proxyName: b.proxyName, testUrl: null)) ??
            99999;
        if (da > 0 && db > 0 && da != db) return da.compareTo(db);
      }
      return a.proxyName.compareTo(b.proxyName);
    });

    final countries = <String>{
      for (final c in rawCandidates) c.countryCode.toUpperCase(),
    }.toList()..sort();

    final filtered = rawCandidates.where((c) {
      if (_nodeCountryFilter != 'ALL' &&
          c.countryCode.toUpperCase() != _nodeCountryFilter) {
        return false;
      }
      if (_nodeSearchQuery.trim().isNotEmpty &&
          !c.proxyName.toLowerCase().contains(
            _nodeSearchQuery.trim().toLowerCase(),
          )) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Cross-Subscription Selector Strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Text(
                '选择订阅源：',
                style: TextStyle(color: theme.muted, fontSize: 11),
              ),
              const SizedBox(width: 6),
              for (final p in realProfiles)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _miniSegmentPill(
                    theme: theme,
                    active: effectiveProfileId == p.id,
                    label: p.id == currentId
                        ? '${p.realLabel}（当前）'
                        : p.realLabel,
                    onTap: () => setState(() {
                      _browsingProfileId = p.id;
                      _nodeCountryFilter = 'ALL';
                    }),
                  ),
                ),
              _miniSegmentPill(
                theme: theme,
                active: false,
                label: '+ 导入新订阅',
                onTap: () => setState(
                  () => _activeTab = AiProxyReplaceTab.importSubscription,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Search + One-Click Batch Speed Test Button
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 35,
                child: TextField(
                  onChanged: (v) => setState(() => _nodeSearchQuery = v),
                  style: TextStyle(color: theme.ink, fontSize: 12),
                  decoration: _inputDecoration(
                    theme,
                    hint: '搜索节点名称（如 家宽 / ISP / US / 日本 / 专线）…',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 15,
                      color: theme.muted,
                    ),
                  ),
                ),
              ),
            ),
            if (isCurrentProfile && summary.isRunning && filtered.isNotEmpty) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey('ai-nodes-batch-speedtest-btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.glow,
                  side: BorderSide(color: theme.line),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                onPressed: _testingNodes
                    ? null
                    : () => _handleBatchTestNodes(filtered),
                icon: Icon(
                  _testingNodes ? Icons.sync_rounded : Icons.speed_rounded,
                  size: 14,
                ),
                label: Text(
                  _testingNodes ? '测速中…' : '一键测速',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (countries.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _miniSegmentPill(
                  theme: theme,
                  active: _nodeCountryFilter == 'ALL',
                  label: '全部合规地区 (${rawCandidates.length})',
                  onTap: () => setState(() => _nodeCountryFilter = 'ALL'),
                ),
                for (final code in countries) ...[
                  const SizedBox(width: 6),
                  _miniSegmentPill(
                    theme: theme,
                    active: _nodeCountryFilter == code,
                    label: code,
                    onTap: () => setState(() => _nodeCountryFilter = code),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 10),

        Expanded(
          child: loadingOffProfile
              ? Center(
                  child: Text(
                    '正在读取该订阅中的可用海外节点…',
                    style: TextStyle(color: theme.soft, fontSize: 12),
                  ),
                )
              : filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        rawCandidates.isEmpty
                            ? '该订阅中暂无可用的美/日/新/英等合规地区节点'
                            : '没有匹配当前筛选条件的节点',
                        style: TextStyle(
                          color: theme.ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '若旧订阅已过期失效，您可以直接粘贴一条新家宽代理或导入新的订阅链接顶替。',
                        style: TextStyle(color: theme.muted, fontSize: 11.5),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: theme.glow,
                              foregroundColor: const Color(0xFF041017),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => setState(
                              () => _activeTab = AiProxyReplaceTab.customProxy,
                            ),
                            child: const Text('粘贴新家宽 / 单节点'),
                          ),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: theme.ink,
                              side: BorderSide(color: theme.line),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => setState(
                              () => _activeTab =
                                  AiProxyReplaceTab.importSubscription,
                            ),
                            child: const Text('导入新订阅顶替'),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 355,
                    mainAxisExtent: 64,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, idx) {
                    final item = filtered[idx];
                    final selected =
                        isCurrentProfile && summary.pinnedNode == item.proxyName;
                    final delay = isCurrentProfile
                        ? ref.watch(
                            delayProvider(
                              proxyName: item.proxyName,
                              testUrl: null,
                            ),
                          )
                        : null;
                    final isTimedOut = delay != null && delay <= 0;
                    final cachedPurity = runtime.purityByProxy[item.proxyName];

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        final rootCtx =
                            globalState.navigatorKey.currentContext;
                        final ctrl = ref.read(aiShieldControllerProvider);
                        Navigator.of(context).pop();
                        if (effectiveProfileId != null && !isCurrentProfile) {
                          ctrl.selectCrossProfileAiNode(
                            profileId: effectiveProfileId,
                            candidate: item,
                            context: rootCtx,
                          );
                        } else {
                          ctrl.selectAiNode(item, context: rootCtx);
                        }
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
                                      color: isTimedOut
                                          ? theme.muted
                                          : theme.ink,
                                      fontSize: 12,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    !isCurrentProfile
                                        ? '点击自动切至此订阅并锁定'
                                        : (cachedPurity != null
                                              ? '净度 ${cachedPurity.tier.label} · ${cachedPurity.lineTypeLabel}'
                                              : '分组：${stripLeadingFlagEmoji(item.groupName)}'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: !isCurrentProfile
                                          ? theme.glow
                                          : (cachedPurity != null
                                                ? theme.aqua
                                                : theme.muted),
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              !isCurrentProfile
                                  ? '跨订阅接管'
                                  : (delay != null && delay > 0
                                        ? '$delay ms'
                                        : (isTimedOut ? '超时' : '待测')),
                              style: TextStyle(
                                color: !isCurrentProfile
                                    ? theme.glow
                                    : (delay != null && delay > 0
                                          ? theme.aqua
                                          : (isTimedOut
                                                ? const Color(0xFFFF9B9B)
                                                : theme.muted)),
                                fontSize: 10.5,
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
    );
  }

  Widget _buildImportSubscriptionTab({
    required MorewaterTheme theme,
    required AiShieldConfig cfg,
    required PatchClashConfig patchCfg,
    required bool hasRealSubscriptionRelay,
  }) {
    final raw = _subUrlCtrl.text.trim();
    final maybeSingleProxy = raw.isNotEmpty && !looksLikeSubscriptionUrl(raw)
        ? parseAiCustomProxyInput(
            raw,
            hasSubscriptionRelayAvailable: hasRealSubscriptionRelay,
            forbiddenLocalPort: cfg.dedicatedPort,
            forbiddenMixedPort: patchCfg.mixedPort,
          )
        : null;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: theme.background.withValues(alpha: 0.52),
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
                            '粘贴新的机场 / 专线订阅网址，一步替换失效旧订阅',
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _pasteFromClipboard(_subUrlCtrl),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.panelActive,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: theme.line),
                            ),
                            child: Text(
                              '粘贴剪贴板',
                              style: TextStyle(
                                color: theme.glow,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '导入成功后将自动完成三步：① 切换为主用订阅（不再停留在死掉的旧订阅上） → ② 优先挑选美/日/新家宽或合规节点 → ③ 无缝接管 AI 护航专口。',
                      style: TextStyle(
                        color: theme.soft,
                        fontSize: 11,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('ai-import-sub-url-input'),
                      controller: _subUrlCtrl,
                      minLines: 2,
                      maxLines: 3,
                      onChanged: (_) => setState(() => _subFeedbackMsg = null),
                      style: TextStyle(color: theme.ink, fontSize: 12.5),
                      decoration: _inputDecoration(
                        theme,
                        hint:
                            'https://example.com/api/v1/client/subscribe?token=...',
                      ),
                    ),
                  ],
                ),
              ),

              if (maybeSingleProxy?.kind == AiParsedInputKind.customProxy &&
                  maybeSingleProxy?.entry != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: theme.sand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: theme.sand.withValues(alpha: 0.42),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '识别到这是单条「${protocolDisplayLabel(maybeSingleProxy!.entry!.protocol)}」而非订阅网址，可直接作为独立代理顶替：',
                          style: TextStyle(color: theme.ink, fontSize: 11.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.glow,
                          foregroundColor: const Color(0xFF041017),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          setState(() {
                            _pasteCtrl.text = raw;
                            _useStructuredFields = false;
                            _activeTab = AiProxyReplaceTab.customProxy;
                          });
                        },
                        child: const Text(
                          '切到独立代理添加',
                          style: TextStyle(
                            fontSize: 11,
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

        if (_subFeedbackMsg != null) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (_subFeedbackOk ? theme.aqua : const Color(0xFFFF7A7A))
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: (_subFeedbackOk ? theme.aqua : const Color(0xFFFF7A7A))
                    .withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              _subFeedbackMsg!,
              style: TextStyle(
                color: _subFeedbackOk ? theme.aqua : const Color(0xFFFF9B9B),
                fontSize: 11.5,
              ),
            ),
          ),
        ],

        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const ValueKey('ai-import-sub-submit-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: theme.glow,
              foregroundColor: const Color(0xFF041017),
              padding: const EdgeInsets.symmetric(vertical: 12.5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            onPressed: (_submittingSub || raw.isEmpty)
                ? null
                : () => _handleImportSubscription(raw),
            child: Text(
              _submittingSub
                  ? '正在拉取新订阅并切换 AI 专口…'
                  : '导入新订阅并立即接管 AI 护航',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(
    MorewaterTheme theme, {
    required String hint,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: theme.muted, fontSize: 11.5),
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: theme.background.withValues(alpha: 0.58),
      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: theme.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: theme.glow),
      ),
    );
  }

  Widget _miniSegmentPill({
    required MorewaterTheme theme,
    required bool active,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9.5, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? theme.glow.withValues(alpha: 0.18)
              : theme.background.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? theme.glow : theme.line),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? theme.glow : theme.soft,
            fontSize: 11,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
