import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SmartProxyScorer', () {
    const scorer = SmartProxyScorer();
    final now = DateTime(2026, 6, 13, 12);
    const current = SmartProxyCandidate(
      profileId: '1',
      groupName: 'Auto',
      proxyName: 'JP Current',
      countryCode: 'JP',
    );
    const stable = SmartProxyCandidate(
      profileId: '1',
      groupName: 'Auto',
      proxyName: 'JP Stable',
      countryCode: 'JP',
    );

    test('ranks stable node above low-latency but spiky node', () {
      const spiky = SmartProxyCandidate(
        profileId: '1',
        groupName: 'Auto',
        proxyName: 'JP Spiky',
        countryCode: 'JP',
      );
      final scores = scorer.score(
        candidates: [spiky, stable],
        samples: [
          _sample(spiky, 40, now, secondsAgo: 40),
          _sample(spiky, 900, now, secondsAgo: 30),
          _sample(spiky, 42, now, secondsAgo: 20),
          _sample(stable, 90, now, secondsAgo: 40),
          _sample(stable, 95, now, secondsAgo: 30),
          _sample(stable, 100, now, secondsAgo: 20),
        ],
        now: now,
      );

      expect(scores.first.candidate.proxyName, 'JP Stable');
      expect(scores.first.p95Delay, 100);
      expect(scores.first.level, SmartProxyStabilityLevel.excellent);
    });

    test('fast failover wins when current node fails twice', () {
      final recommendation = scorer.recommend(
        candidates: [current, stable],
        samples: [
          _sample(current, -1, now, secondsAgo: 30),
          _sample(current, -1, now, secondsAgo: 20),
          _sample(stable, 120, now, secondsAgo: 30),
          _sample(stable, 110, now, secondsAgo: 20),
        ],
        now: now,
        policy: SmartProxyPolicy.daily,
        currentCandidateId: current.id,
      );

      expect(recommendation.decision, SmartProxyDecisionType.fastFailover);
      expect(recommendation.recommended?.candidate.proxyName, 'JP Stable');
    });

    test('cooldown blocks optimization switching', () {
      final recommendation = scorer.recommend(
        candidates: [current, stable],
        samples: [
          _sample(current, 500, now, secondsAgo: 80),
          _sample(current, 520, now, secondsAgo: 70),
          _sample(stable, 80, now, secondsAgo: 80),
          _sample(stable, 90, now, secondsAgo: 70),
        ],
        now: now,
        policy: SmartProxyPolicy.daily,
        currentCandidateId: current.id,
        lastSwitchAt: now.subtract(const Duration(minutes: 5)),
      );

      expect(recommendation.decision, SmartProxyDecisionType.cooldown);
      expect(recommendation.recommended?.candidate.proxyName, 'JP Current');
    });

    test('manual override protects the user selected node', () {
      final recommendation = scorer.recommend(
        candidates: [current, stable],
        samples: [
          _sample(current, 480, now, secondsAgo: 50),
          _sample(stable, 80, now, secondsAgo: 50),
        ],
        now: now,
        policy: SmartProxyPolicy.daily,
        currentCandidateId: current.id,
        manualOverrideAt: now.subtract(const Duration(minutes: 3)),
      );

      expect(recommendation.decision, SmartProxyDecisionType.manualOverride);
      expect(recommendation.recommended?.candidate.proxyName, 'JP Current');
    });

    test('deep policy is conservative for optimization switches', () {
      final daily = scorer.recommend(
        candidates: [current, stable],
        samples: [
          _sample(current, 320, now, secondsAgo: 60),
          _sample(current, 390, now, secondsAgo: 40),
          _sample(stable, 180, now, secondsAgo: 60),
          _sample(stable, 175, now, secondsAgo: 40),
        ],
        now: now,
        policy: SmartProxyPolicy.daily,
        currentCandidateId: current.id,
      );
      final deep = scorer.recommend(
        candidates: [current, stable],
        samples: [
          _sample(current, 320, now, secondsAgo: 60),
          _sample(current, 390, now, secondsAgo: 40),
          _sample(stable, 180, now, secondsAgo: 60),
          _sample(stable, 175, now, secondsAgo: 40),
        ],
        now: now,
        policy: SmartProxyPolicy.deep,
        currentCandidateId: current.id,
      );

      expect(daily.decision, SmartProxyDecisionType.recommendSwitch);
      expect(deep.decision, SmartProxyDecisionType.keepCurrent);
    });

    test('maps visible nodes to A/B/C grades and hides bad nodes', () {
      final scores = [
        _score('JP A', score: 92, medianDelay: 60),
        _score('JP B', score: 74, medianDelay: 180),
        _score('JP C', score: 52, medianDelay: 430),
        _score(
          'JP Down',
          score: 10,
          medianDelay: null,
          consecutiveFailures: 2,
          timeoutRate: 1,
          level: SmartProxyStabilityLevel.down,
        ),
      ];
      final byName = {
        for (final score in scores) score.candidate.proxyName: score,
      };

      expect(gradeSmartProxyScore(byName['JP A']), SmartProxyGrade.a);
      expect(gradeSmartProxyScore(byName['JP B']), SmartProxyGrade.b);
      expect(gradeSmartProxyScore(byName['JP C']), SmartProxyGrade.c);
      expect(gradeSmartProxyScore(byName['JP Down']), SmartProxyGrade.hidden);
      expect(
        visibleSmartProxyScores(
          scores,
        ).map((score) => score.candidate.proxyName),
        isNot(contains('JP Down')),
      );
    });

    test('classifies latency bands for colored millisecond display', () {
      expect(delayBandForMs(42), SmartProxyDelayBand.fast);
      expect(delayBandForMs(180), SmartProxyDelayBand.normal);
      expect(delayBandForMs(320), SmartProxyDelayBand.slow);
      expect(delayBandForMs(-1), SmartProxyDelayBand.hidden);
      expect(delayBandForMs(520), SmartProxyDelayBand.hidden);
    });
  });

  group('SmartProxy country inference', () {
    test('recognizes common country aliases', () {
      expect(inferSmartProxyCountryCode('Auto 日本 01'), 'JP');
      expect(inferSmartProxyCountryCode('香港 HK Premium'), 'HK');
      expect(inferSmartProxyCountryCode('Singapore SG'), 'SG');
      expect(inferSmartProxyCountryCode('Unknown Node'), isNull);
    });
  });

  group('SmartProxy probe planning', () {
    test('builds same-country candidates and ignores unknown countries', () {
      final candidates = buildSmartProxyCandidates(
        profileId: '1',
        countryCode: 'JP',
        groups: const [
          Group(
            name: 'Auto',
            type: GroupType.Selector,
            all: [
              Proxy(name: '日本 01', type: 'ss'),
              Proxy(name: 'JP 02', type: 'ss'),
              Proxy(name: 'Unknown Node', type: 'ss'),
              Proxy(name: 'Singapore 01', type: 'ss'),
            ],
          ),
        ],
      );

      expect(candidates.map((candidate) => candidate.proxyName), [
        '日本 01',
        'JP 02',
      ]);
    });

    test('selects current node first and limits background probes', () {
      const current = SmartProxyCandidate(
        profileId: '1',
        groupName: 'Auto',
        proxyName: 'JP Current',
        countryCode: 'JP',
      );
      final selected = selectSmartProxyProbeCandidates(
        currentCandidate: current,
        maxCandidates: 2,
        candidates: const [
          SmartProxyCandidate(
            profileId: '1',
            groupName: 'Auto',
            proxyName: 'JP Backup',
            countryCode: 'JP',
          ),
          SmartProxyCandidate(
            profileId: '1',
            groupName: 'Auto',
            proxyName: 'SG Backup',
            countryCode: 'SG',
          ),
        ],
      );

      expect(selected.map((candidate) => candidate.proxyName), [
        'JP Current',
        'JP Backup',
      ]);
    });

    test(
      'orders failover targets by same-country vendor before cross-country',
      () {
        final ordered = orderFailoverTargets(
          countryCode: 'JP',
          targets: const [
            BeginnerProxyTarget(
              groupName: 'TAG',
              proxyName: 'SG 01',
              profileId: 2,
              countryCode: 'SG',
            ),
            BeginnerProxyTarget(
              groupName: 'SSRDOG',
              proxyName: '日本 01',
              profileId: 3,
              countryCode: 'JP',
            ),
            BeginnerProxyTarget(
              groupName: 'Local',
              proxyName: 'JP 02',
              countryCode: 'JP',
            ),
          ],
        );

        expect(ordered.map((target) => target.proxyName), ['日本 01', 'SG 01']);
      },
    );
  });
}

SmartProxyProbeSample _sample(
  SmartProxyCandidate candidate,
  int delayMs,
  DateTime now, {
  required int secondsAgo,
}) {
  return SmartProxyProbeSample.delay(
    candidate: candidate,
    eventType: SmartProxyProbeEventType.manualTest,
    delayMs: delayMs,
    createdAt: now.subtract(Duration(seconds: secondsAgo)),
  );
}

SmartProxyScore _score(
  String proxyName, {
  required int score,
  required int? medianDelay,
  int consecutiveFailures = 0,
  double timeoutRate = 0,
  SmartProxyStabilityLevel level = SmartProxyStabilityLevel.normal,
}) {
  return SmartProxyScore(
    candidate: SmartProxyCandidate(
      profileId: '1',
      groupName: 'Auto',
      proxyName: proxyName,
      countryCode: 'JP',
    ),
    score: score,
    medianDelay: medianDelay,
    p95Delay: medianDelay,
    jitter: 0,
    timeoutRate: timeoutRate,
    consecutiveFailures: consecutiveFailures,
    recentSuccessRate: timeoutRate == 1 ? 0 : 1,
    level: level,
    reasons: const [],
  );
}
