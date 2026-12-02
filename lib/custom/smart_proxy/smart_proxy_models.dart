import 'package:fl_clash/models/models.dart';

enum SmartProxyPolicy { daily, deep }

enum SmartProxyProbeEventType {
  manualTest,
  applyModeProbe,
  startupProbe,
  backgroundProbe,
  connectivityChanged,
  switchEvent,
}

enum SmartProxyStabilityLevel {
  untested,
  excellent,
  stable,
  normal,
  risky,
  down,
}

enum SmartProxyDecisionType {
  noCandidate,
  keepCurrent,
  recommendSwitch,
  fastFailover,
  cooldown,
  manualOverride,
}

enum SmartProxyGrade { a, b, c, hidden }

enum SmartProxyDelayBand { fast, normal, slow, hidden, unknown }

class SmartProxyCandidate {
  final String profileId;
  final String groupName;
  final String proxyName;
  final String countryCode;
  final String? source;

  const SmartProxyCandidate({
    required this.profileId,
    required this.groupName,
    required this.proxyName,
    required this.countryCode,
    this.source,
  });

  String get id =>
      [profileId, groupName, proxyName, countryCode, source ?? ''].join('|');
}

class SmartProxyProbeSample {
  final SmartProxyCandidate candidate;
  final SmartProxyProbeEventType eventType;
  final int? delayMs;
  final bool success;
  final DateTime createdAt;
  final String? failureReason;
  final String? testUrl;

  const SmartProxyProbeSample({
    required this.candidate,
    required this.eventType,
    required this.delayMs,
    required this.success,
    required this.createdAt,
    this.failureReason,
    this.testUrl,
  });

  factory SmartProxyProbeSample.delay({
    required SmartProxyCandidate candidate,
    required SmartProxyProbeEventType eventType,
    required int delayMs,
    required DateTime createdAt,
    String? testUrl,
  }) {
    return SmartProxyProbeSample(
      candidate: candidate,
      eventType: eventType,
      delayMs: delayMs,
      success: delayMs > 0,
      createdAt: createdAt,
      failureReason: delayMs <= 0 ? 'timeout' : null,
      testUrl: testUrl,
    );
  }
}

class SmartProxyScore {
  final SmartProxyCandidate candidate;
  final int score;
  final int? medianDelay;
  final int? p95Delay;
  final int? jitter;
  final double timeoutRate;
  final int consecutiveFailures;
  final double recentSuccessRate;
  final SmartProxyStabilityLevel level;
  final List<String> reasons;

  const SmartProxyScore({
    required this.candidate,
    required this.score,
    required this.medianDelay,
    required this.p95Delay,
    required this.jitter,
    required this.timeoutRate,
    required this.consecutiveFailures,
    required this.recentSuccessRate,
    required this.level,
    required this.reasons,
  });
}

class SmartProxyRecommendation {
  final SmartProxyDecisionType decision;
  final SmartProxyScore? current;
  final SmartProxyScore? recommended;
  final String reason;

  const SmartProxyRecommendation({
    required this.decision,
    required this.current,
    required this.recommended,
    required this.reason,
  });
}

class SmartProxyRecommendationRequest {
  final SmartProxyPolicy policy;
  final SmartProxyCandidate currentCandidate;
  final List<SmartProxyCandidate> candidates;
  final List<SmartProxyProbeSample> sessionSamples;
  final DateTime now;
  final Duration historyWindow;
  final DateTime? lastSwitchAt;
  final DateTime? manualOverrideAt;

  const SmartProxyRecommendationRequest({
    required this.policy,
    required this.currentCandidate,
    required this.candidates,
    required this.sessionSamples,
    required this.now,
    this.historyWindow = const Duration(hours: 6),
    this.lastSwitchAt,
    this.manualOverrideAt,
  });
}

class SmartProxyProbePlan {
  final BeginnerProxyTarget target;
  final SmartProxyPolicy policy;
  final SmartProxyCandidate currentCandidate;
  final List<SmartProxyCandidate> candidates;

  const SmartProxyProbePlan({
    required this.target,
    required this.policy,
    required this.currentCandidate,
    required this.candidates,
  });
}

extension SmartProxyGradeText on SmartProxyGrade {
  String get label => switch (this) {
    SmartProxyGrade.a => 'A 优秀',
    SmartProxyGrade.b => 'B 稳定',
    SmartProxyGrade.c => 'C 可用',
    SmartProxyGrade.hidden => '隐藏',
  };
}
