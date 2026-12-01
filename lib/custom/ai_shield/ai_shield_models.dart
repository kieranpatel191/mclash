enum AiPurityTier {
  f('F'),
  d('D'),
  c('C'),
  b('B'),
  a('A'),
  aPlus('A+');

  final String label;
  const AiPurityTier(this.label);

  bool get isFailoverQualified => index >= AiPurityTier.b.index;

  static AiPurityTier fromScore(int? score) {
    if (score == null) return AiPurityTier.f;
    if (score >= 90) return AiPurityTier.aPlus;
    if (score >= 80) return AiPurityTier.a;
    if (score >= 68) return AiPurityTier.b;
    if (score >= 52) return AiPurityTier.c;
    if (score >= 35) return AiPurityTier.d;
    return AiPurityTier.f;
  }
}

enum AiShieldChannelStatus {
  disabled('未开启'),
  starting('正在建立通道'),
  protecting('护航中'),
  nonRuleHardLocked('硬锁保护中'),
  circuitBroken('已熔断防漏'),
  portConflict('端口待接管');

  final String label;
  const AiShieldChannelStatus(this.label);
}

/// 「AI 护航」横向二级导航页签（彻底解耦单列长滚与密集下拉菜单）。
enum AiShieldSubTab {
  cockpit('驾驶舱总览', '状态机与 3D 拓扑'),
  purityAudit('纯净度与 IP 体检', '12 项全链路风控'),
  defenseChannels('三层防线与选线', '11 域状态与沙盒'),
  appsLauncher('AI 应用与启动', '实时连接与防覆盖'),
  telemetryMatrix('四层遥测静默', '7 款客户端治理'),
  logsBackups('动态日志与快照', '事件流与还原');

  final String label;
  final String subtitle;
  const AiShieldSubTab(this.label, this.subtitle);
}

/// 人性化双层交互视角：简洁守护（新手一屏安心）↔ 专业全维（完整 6 板块仪表舱）。
enum AiShieldInterfaceMode {
  standard('简洁视图'),
  pro('全维工作台');

  final String label;
  const AiShieldInterfaceMode(this.label);
}

enum AiTrafficLight {
  green('绿灯全护航'),
  yellow('局部待校准'),
  red('熔断或待启');

  final String label;
  const AiTrafficLight(this.label);
}

class AiAuditedDomainTarget {
  final String domain;
  final String purpose;
  final String traceEndpoint;

  const AiAuditedDomainTarget({
    required this.domain,
    required this.purpose,
    required this.traceEndpoint,
  });
}

const List<AiAuditedDomainTarget> kAiShieldAuditedDomains = [
  AiAuditedDomainTarget(
    domain: 'api.anthropic.com',
    purpose: 'Claude 核心对话接口',
    traceEndpoint: 'https://api.anthropic.com/cdn-cgi/trace',
  ),
  AiAuditedDomainTarget(
    domain: 'claude.ai',
    purpose: 'Claude 网页与桌面端',
    traceEndpoint: 'https://claude.ai/cdn-cgi/trace',
  ),
  AiAuditedDomainTarget(
    domain: 'platform.claude.com',
    purpose: 'Claude 开发者控制台',
    traceEndpoint: 'https://platform.claude.com/cdn-cgi/trace',
  ),
  AiAuditedDomainTarget(
    domain: 'anthropic.auth0.com',
    purpose: '账号登录与单点认证',
    traceEndpoint: 'https://anthropic.auth0.com/cdn-cgi/trace',
  ),
  AiAuditedDomainTarget(
    domain: 'challenges.cloudflare.com',
    purpose: '人机与环境安全校验',
    traceEndpoint: 'https://challenges.cloudflare.com/cdn-cgi/trace',
  ),
  AiAuditedDomainTarget(
    domain: 'chatgpt.com',
    purpose: 'OpenAI / Codex 核心服务',
    traceEndpoint: 'https://chatgpt.com/cdn-cgi/trace',
  ),
];

const Set<String> kAiShieldUnsupportedCountries = {
  'CN',
  'HK',
  'MO',
  'RU',
  'BY',
  'KP',
  'IR',
  'SY',
  'CU',
  'VE',
  'AF',
  'CF',
  'SD',
  'SS',
};

bool? isAiSupportedRegion(String? countryCode) {
  final normalized = countryCode?.trim().toUpperCase();
  if (normalized == null || normalized.isEmpty) return null;
  return !kAiShieldUnsupportedCountries.contains(normalized);
}

/// 单域一致性核验结果（严格不含任何明文 IP 字段）。
class AiDomainCheck {
  final String domain;
  final String purpose;
  final String? country;
  final String? colo;
  final int? latencyMs;
  final bool? consistentWithDedicated;
  final bool? supportedRegion;
  final String detail;

  const AiDomainCheck({
    required this.domain,
    required this.purpose,
    this.country,
    this.colo,
    this.latencyMs,
    this.consistentWithDedicated,
    this.supportedRegion,
    required this.detail,
  });

  bool get isHealthy =>
      consistentWithDedicated == true && supportedRegion == true;
}

/// 出口纯净度与匿名 IP 属性摘要（严格仅保留分类布尔属性与评分，零 IP/ASN/城市/组织信息）。
class AiPuritySummary {
  final int? score;
  final AiPurityTier tier;
  final String lineTypeLabel;
  final String regionLabel;
  final String? countryCode;
  final bool? supportedRegion;
  final bool? datacenterFlag;
  final bool? vpnOrProxyFlag;
  final bool? torOrAbuseFlag;
  final bool? warpClean;
  final String sourceNote;

  const AiPuritySummary({
    required this.score,
    required this.tier,
    required this.lineTypeLabel,
    required this.regionLabel,
    this.countryCode,
    this.supportedRegion,
    this.datacenterFlag,
    this.vpnOrProxyFlag,
    this.torOrAbuseFlag,
    this.warpClean,
    required this.sourceNote,
  });

  static const pending = AiPuritySummary(
    score: null,
    tier: AiPurityTier.b,
    lineTypeLabel: '待运行 12 项体检核验',
    regionLabel: '开启或点击体检后生成',
    sourceNote: '内存比对 · 零明文 IP 留存',
  );
}

/// 完整 6 域同出口 + 线路纯净度报告（零明文 IP）。
class AiShieldAuditReport {
  final DateTime checkedAt;
  final String? proxyName;
  final int port;
  final AiShieldChannelStatus channelStatus;
  final List<AiDomainCheck> domainChecks;
  final AiPuritySummary purity;

  const AiShieldAuditReport({
    required this.checkedAt,
    required this.proxyName,
    required this.port,
    required this.channelStatus,
    required this.domainChecks,
    required this.purity,
  });

  int get consistentDomainCount => domainChecks
      .where(
        (d) => d.consistentWithDedicated == true && d.supportedRegion != false,
      )
      .length;

  bool get allDomainsConsistent =>
      domainChecks.isNotEmpty && consistentDomainCount == domainChecks.length;

  /// 是否满足「同国高洁净度备线」准入门槛（合规地区 + 净度 >= B + 无 Tor/滥用标记）。
  bool get isFailoverEligible =>
      channelStatus != AiShieldChannelStatus.circuitBroken &&
      purity.supportedRegion == true &&
      purity.tier.isFailoverQualified &&
      purity.torOrAbuseFlag != true;

  String toRedactedReportText({
    required int localPenalty,
    required String localRiskGrade,
    required List<String> topIssues,
    required int sandboxPassCount,
    required int sandboxTotalCount,
  }) {
    final stamp =
        '${checkedAt.year}-${checkedAt.month.toString().padLeft(2, '0')}-${checkedAt.day.toString().padLeft(2, '0')} '
        '${checkedAt.hour.toString().padLeft(2, '0')}:${checkedAt.minute.toString().padLeft(2, '0')}:${checkedAt.second.toString().padLeft(2, '0')}';
    final lines = <String>[
      'Mclash · AI 护航 12 项全链路脱敏体检报告｜$stamp',
      '通道状态：${channelStatus.label}（本地专口 127.0.0.1:$port · 禁 UDP）',
      '多域一致性：$consistentDomainCount/${domainChecks.length} 核心 AI 域同出口｜沙盒探针：$sandboxPassCount/$sandboxTotalCount 通过',
      '出口属性：${purity.lineTypeLabel}｜地区：${purity.regionLabel}｜纯净档位：${purity.tier.label}${purity.score != null ? '（${purity.score} 分）' : ''}',
      '本机 100 权重环境归因：$localRiskGrade（扣分 -$localPenalty）',
      topIssues.isEmpty
          ? '优先修复建议：无（全部高权重防漏项已达标）'
          : '优先修复建议：${topIssues.join('、')}',
      '隐私安全边界：本报告全程仅做内存比对，不含任何明文公网 IP、ASN、订阅地址或密钥。',
    ];
    return lines.join('\n');
  }
}

class AiPortConflictInfo {
  final bool hasConflict;
  final int port;
  final String ownerLabel;
  final bool hasClashVerge;
  final bool hasExternalGuardProcess;
  final int suggestedBackupPort;

  const AiPortConflictInfo({
    required this.hasConflict,
    required this.port,
    required this.ownerLabel,
    required this.hasClashVerge,
    required this.hasExternalGuardProcess,
    required this.suggestedBackupPort,
  });

  static const none = AiPortConflictInfo(
    hasConflict: false,
    port: 27890,
    ownerLabel: '',
    hasClashVerge: false,
    hasExternalGuardProcess: false,
    suggestedBackupPort: 27891,
  );
}

/// 双通道示波器与状态脉冲单次采样点。
class AiTelemetrySample {
  final DateTime at;
  final int? dedicatedLatencyMs;
  final int? everydayLatencyMs;
  final int dedicatedSockets;
  final int localSockets;
  final int everydaySockets;
  final int leakSockets;
  final AiTrafficLight light;

  const AiTelemetrySample({
    required this.at,
    this.dedicatedLatencyMs,
    this.everydayLatencyMs,
    this.dedicatedSockets = 0,
    this.localSockets = 0,
    this.everydaySockets = 0,
    this.leakSockets = 0,
    required this.light,
  });
}

/// 固定容量双通道实时示波环形缓冲区（默认 36 点）。
class AiTelemetryRingBuffer {
  static const int defaultCapacity = 36;
  final List<AiTelemetrySample> samples;
  final int capacity;

  const AiTelemetryRingBuffer({
    this.samples = const [],
    this.capacity = defaultCapacity,
  });

  AiTelemetryRingBuffer append(AiTelemetrySample sample) {
    final next = <AiTelemetrySample>[...samples, sample];
    if (next.length > capacity) {
      next.removeRange(0, next.length - capacity);
    }
    return AiTelemetryRingBuffer(samples: next, capacity: capacity);
  }

  List<int> get validDedicatedLatencies => [
    for (final s in samples)
      if (s.dedicatedLatencyMs != null) s.dedicatedLatencyMs!,
  ];

  int? get minDedicatedMs {
    final vals = validDedicatedLatencies;
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a < b ? a : b);
  }

  int? get maxDedicatedMs {
    final vals = validDedicatedLatencies;
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a > b ? a : b);
  }

  double? get avgDedicatedMs {
    final vals = validDedicatedLatencies;
    if (vals.isEmpty) return null;
    final sum = vals.fold<int>(0, (a, b) => a + b);
    return sum / vals.length;
  }

  double? get jitterMs {
    final lo = minDedicatedMs;
    final hi = maxDedicatedMs;
    if (lo == null || hi == null) return null;
    return (hi - lo) / 4.0;
  }

  int get stabilityPercent {
    if (samples.isEmpty) return 100;
    final okCount = samples
        .where(
          (s) => s.dedicatedLatencyMs != null && s.light != AiTrafficLight.red,
        )
        .length;
    return ((okCount / samples.length) * 100).round();
  }

  List<AiTelemetrySample> get recentPulse => samples.length <= 18
      ? samples
      : samples.sublist(samples.length - 18);
}

/// 实时状态机变更事件（供「动态日志与快照 -> 状态机变更流」展示）。
class AiStatusEvent {
  final String id;
  final DateTime at;
  final String severity;
  final String title;
  final String detail;

  const AiStatusEvent({
    required this.id,
    required this.at,
    required this.severity,
    required this.title,
    required this.detail,
  });
}

/// 根因折叠诊断条目（将连带告警收敛为真正根因，消除红字焦虑）。
class AiRootCauseItem {
  final String id;
  final String title;
  final String detail;
  final String severity;
  final String? actionKey;
  final String? actionLabel;

  const AiRootCauseItem({
    required this.id,
    required this.title,
    required this.detail,
    required this.severity,
    this.actionKey,
    this.actionLabel,
  });
}

class AiRootCauseDiagnosis {
  final List<String> healthyBaselines;
  final List<AiRootCauseItem> primaryCauses;
  final int cascadingCount;
  final bool isAllClear;
  final String headline;
  final String explanation;
  final String? primaryActionKey;
  final String? primaryActionLabel;

  const AiRootCauseDiagnosis({
    required this.healthyBaselines,
    required this.primaryCauses,
    required this.cascadingCount,
    required this.isAllClear,
    required this.headline,
    required this.explanation,
    this.primaryActionKey,
    this.primaryActionLabel,
  });
}

/// 新手 1 → 2 → 3 渐进上手引导模型。
class AiOnboardingStep {
  final int number;
  final String title;
  final String subtitle;
  final String technicalHint;
  final bool completed;
  final bool isCurrent;
  final String actionKey;
  final String actionLabel;

  const AiOnboardingStep({
    required this.number,
    required this.title,
    required this.subtitle,
    required this.technicalHint,
    required this.completed,
    required this.isCurrent,
    required this.actionKey,
    required this.actionLabel,
  });
}
