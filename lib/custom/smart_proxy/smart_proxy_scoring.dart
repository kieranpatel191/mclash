import 'dart:math';

import 'smart_proxy_models.dart';

const smartProxyCooldown = Duration(minutes: 15);
const _window = Duration(hours: 6);

class SmartProxyScorer {
  const SmartProxyScorer();

  List<SmartProxyScore> score({
    required List<SmartProxyCandidate> candidates,
    required List<SmartProxyProbeSample> samples,
    required DateTime now,
    String? currentCandidateId,
  }) {
    final cutoff = now.subtract(_window);
    return candidates.map((candidate) {
      final candidateSamples =
          samples
              .where(
                (sample) =>
                    sample.candidate.id == candidate.id &&
                    !sample.createdAt.isBefore(cutoff),
              )
              .toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return _scoreCandidate(
        candidate,
        candidateSamples,
        currentCandidateId == candidate.id,
      );
    }).toList()..sort((a, b) => b.score.compareTo(a.score));
  }

  SmartProxyRecommendation recommend({
    required List<SmartProxyCandidate> candidates,
    required List<SmartProxyProbeSample> samples,
    required DateTime now,
    required SmartProxyPolicy policy,
    String? currentCandidateId,
    DateTime? lastSwitchAt,
    DateTime? manualOverrideAt,
  }) {
    final scores = score(
      candidates: candidates,
      samples: samples,
      now: now,
      currentCandidateId: currentCandidateId,
    );
    if (scores.isEmpty) {
      return const SmartProxyRecommendation(
        decision: SmartProxyDecisionType.noCandidate,
        current: null,
        recommended: null,
        reason: '当前没有可用候选节点',
      );
    }
    final current = _findScore(scores, currentCandidateId);
    final best = scores.first;
    if (manualOverrideAt != null &&
        now.difference(manualOverrideAt) < smartProxyCooldown) {
      return SmartProxyRecommendation(
        decision: SmartProxyDecisionType.manualOverride,
        current: current,
        recommended: current ?? best,
        reason: '你刚手动选择过节点，暂时不自动覆盖',
      );
    }
    if (lastSwitchAt != null &&
        now.difference(lastSwitchAt) < smartProxyCooldown) {
      return SmartProxyRecommendation(
        decision: SmartProxyDecisionType.cooldown,
        current: current,
        recommended: current ?? best,
        reason: '刚完成切换，等待连接稳定后再建议优化',
      );
    }
    if (current == null) {
      return SmartProxyRecommendation(
        decision: SmartProxyDecisionType.keepCurrent,
        current: null,
        recommended: best,
        reason: '已找到当前国家下最稳的候选节点',
      );
    }
    if (current.consecutiveFailures >= 2 &&
        best.candidate.id != current.candidate.id) {
      return SmartProxyRecommendation(
        decision: SmartProxyDecisionType.fastFailover,
        current: current,
        recommended: best,
        reason: '当前节点连续失败，建议切到同国家备用节点',
      );
    }
    final threshold = policy == SmartProxyPolicy.daily ? 15 : 22;
    if (best.candidate.id != current.candidate.id &&
        best.score - current.score >= threshold &&
        best.consecutiveFailures == 0) {
      // 深度代理重兜底、不追求最低延迟（PRD §8）：仅延迟更优时保守保持当前，
      // 不再出现“决策=建议切换 / 理由=保守观察”的自相矛盾。
      if (policy != SmartProxyPolicy.daily) {
        return SmartProxyRecommendation(
          decision: SmartProxyDecisionType.keepCurrent,
          current: current,
          recommended: current,
          reason: '深度代理重兜底，当前节点正常就保守不切',
        );
      }
      return SmartProxyRecommendation(
        decision: SmartProxyDecisionType.recommendSwitch,
        current: current,
        recommended: best,
        reason: '同国家候选更稳定，可考虑切换',
      );
    }
    return SmartProxyRecommendation(
      decision: SmartProxyDecisionType.keepCurrent,
      current: current,
      recommended: current,
      reason: current.reasons.first,
    );
  }

  SmartProxyScore _scoreCandidate(
    SmartProxyCandidate candidate,
    List<SmartProxyProbeSample> samples,
    bool isCurrent,
  ) {
    if (samples.isEmpty) {
      return SmartProxyScore(
        candidate: candidate,
        score: isCurrent ? 46 : 44,
        medianDelay: null,
        p95Delay: null,
        jitter: null,
        timeoutRate: 0,
        consecutiveFailures: 0,
        recentSuccessRate: 0,
        level: SmartProxyStabilityLevel.untested,
        reasons: const ['还没有稳定性样本，建议先测速'],
      );
    }
    final delays =
        samples
            .where(
              (sample) =>
                  sample.success &&
                  sample.delayMs != null &&
                  sample.delayMs! > 0,
            )
            .map((sample) => sample.delayMs!)
            .toList()
          ..sort();
    final timeoutRate =
        samples.where((sample) => !sample.success).length / samples.length;
    final consecutiveFailures = _consecutiveFailures(samples);
    final recentSamples = samples.length <= 5
        ? samples
        : samples.sublist(samples.length - 5);
    final recentSuccessRate =
        recentSamples.where((sample) => sample.success).length /
        recentSamples.length;
    final medianDelay = delays.isEmpty ? null : _percentile(delays, 0.5);
    final p95Delay = delays.isEmpty ? null : _percentile(delays, 0.95);
    final jitter = delays.length < 2 ? 0 : _jitter(delays);
    final score = _clampScore(
      100 -
          _delayPenalty(medianDelay) -
          _p95Penalty(p95Delay) -
          min(jitter, 200) ~/ 14 -
          (timeoutRate * 35).round() -
          min(consecutiveFailures * 12, 36).toInt() -
          (isCurrent ? 0 : 4),
    );
    final level = _levelFor(
      score,
      timeoutRate: timeoutRate,
      consecutiveFailures: consecutiveFailures,
    );
    return SmartProxyScore(
      candidate: candidate,
      score: score,
      medianDelay: medianDelay,
      p95Delay: p95Delay,
      jitter: jitter,
      timeoutRate: timeoutRate,
      consecutiveFailures: consecutiveFailures,
      recentSuccessRate: recentSuccessRate,
      level: level,
      reasons: _reasons(
        level: level,
        medianDelay: medianDelay,
        p95Delay: p95Delay,
        timeoutRate: timeoutRate,
        consecutiveFailures: consecutiveFailures,
      ),
    );
  }
}

SmartProxyGrade gradeSmartProxyScore(SmartProxyScore? score) {
  if (score == null || !isSmartProxyScoreVisible(score)) {
    return SmartProxyGrade.hidden;
  }
  if (score.score >= 85) return SmartProxyGrade.a;
  if (score.score >= 65) return SmartProxyGrade.b;
  return SmartProxyGrade.c;
}

bool isSmartProxyScoreVisible(SmartProxyScore score) {
  final delay = score.medianDelay;
  if (score.consecutiveFailures >= 2 || score.timeoutRate >= 0.5) {
    return false;
  }
  if (delay == null || delay > 500) return false;
  return score.score >= 45;
}

bool isSmartProxyScoreVisibleOrUntested(SmartProxyScore? score, int? delayMs) {
  if (score != null) return isSmartProxyScoreVisible(score);
  return delayBandForMs(delayMs) != SmartProxyDelayBand.hidden;
}

List<SmartProxyScore> visibleSmartProxyScores(List<SmartProxyScore> scores) {
  return scores.where(isSmartProxyScoreVisible).toList();
}

SmartProxyDelayBand delayBandForMs(int? delayMs) {
  if (delayMs == null) return SmartProxyDelayBand.unknown;
  if (delayMs < 0 || delayMs > 500) return SmartProxyDelayBand.hidden;
  if (delayMs <= 120) return SmartProxyDelayBand.fast;
  if (delayMs <= 250) return SmartProxyDelayBand.normal;
  return SmartProxyDelayBand.slow;
}

SmartProxyScore? _findScore(List<SmartProxyScore> scores, String? id) {
  if (id == null) return null;
  for (final score in scores) {
    if (score.candidate.id == id) return score;
  }
  return null;
}

int _percentile(List<int> sorted, double percentile) {
  final index = ((sorted.length - 1) * percentile).ceil();
  return sorted[index.clamp(0, sorted.length - 1)];
}

int _jitter(List<int> sorted) {
  final median = _percentile(sorted, 0.5);
  final deviations = sorted.map((delay) => (delay - median).abs()).toList()
    ..sort();
  return _percentile(deviations, 0.5);
}

int _consecutiveFailures(List<SmartProxyProbeSample> samples) {
  var count = 0;
  for (final sample in samples.reversed) {
    if (sample.success) break;
    count++;
  }
  return count;
}

int _delayPenalty(int? delay) {
  if (delay == null) return 32;
  if (delay <= 120) return 0;
  return min((delay - 120) ~/ 16, 28);
}

int _p95Penalty(int? delay) {
  if (delay == null) return 20;
  if (delay <= 240) return 0;
  return min((delay - 240) ~/ 24, 24);
}

int _clampScore(int score) => score.clamp(0, 100);

SmartProxyStabilityLevel _levelFor(
  int score, {
  required double timeoutRate,
  required int consecutiveFailures,
}) {
  if (consecutiveFailures >= 2 || timeoutRate >= 0.5) {
    return SmartProxyStabilityLevel.down;
  }
  if (score >= 88) return SmartProxyStabilityLevel.excellent;
  if (score >= 72) return SmartProxyStabilityLevel.stable;
  if (score >= 55) return SmartProxyStabilityLevel.normal;
  return SmartProxyStabilityLevel.risky;
}

List<String> _reasons({
  required SmartProxyStabilityLevel level,
  required int? medianDelay,
  required int? p95Delay,
  required double timeoutRate,
  required int consecutiveFailures,
}) {
  if (level == SmartProxyStabilityLevel.down) {
    return ['最近经常连不上，不建议用'];
  }
  if (medianDelay == null) return ['还没测过速'];
  if (level == SmartProxyStabilityLevel.excellent) {
    return ['延迟 ${medianDelay}ms，很稳定'];
  }
  if (level == SmartProxyStabilityLevel.stable) {
    return ['延迟 ${p95Delay ?? medianDelay}ms，稳定可用'];
  }
  if (timeoutRate > 0) {
    return ['最近偶尔连不上，建议观察'];
  }
  if (consecutiveFailures > 0) {
    return ['最近一次失败，暂不建议自动切换'];
  }
  return ['可用但稳定性一般'];
}
