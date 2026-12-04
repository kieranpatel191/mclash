import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/database/database.dart';
import 'package:test/test.dart';

void main() {
  group('SmartProxyProbeRecordsDao', () {
    late Database database;

    setUp(() {
      database = Database(NativeDatabase.memory());
    });

    tearDown(() async {
      await database.close();
    });

    test(
      'stores and queries local probe records by profile country window',
      () async {
        final now = DateTime(2026, 6, 13, 12);
        await database.smartProxyProbeRecordsDao.put(
          _record(
            profileId: 'p1',
            countryCode: 'JP',
            proxyName: 'JP 01',
            delayMs: 88,
            createdAt: now.subtract(const Duration(minutes: 5)),
          ),
        );
        await database.smartProxyProbeRecordsDao.put(
          _record(
            profileId: 'p1',
            countryCode: 'SG',
            proxyName: 'SG 01',
            delayMs: 120,
            createdAt: now.subtract(const Duration(minutes: 4)),
          ),
        );
        await database.smartProxyProbeRecordsDao.put(
          _record(
            profileId: 'p2',
            countryCode: 'JP',
            proxyName: 'JP 02',
            delayMs: 95,
            createdAt: now.subtract(const Duration(minutes: 3)),
          ),
        );

        final records = await database.smartProxyProbeRecordsDao.queryWindow(
          profileId: 'p1',
          countryCode: 'JP',
          since: now.subtract(const Duration(minutes: 10)),
        );

        expect(records, hasLength(1));
        expect(records.single.proxyName, 'JP 01');
        expect(records.single.delayMs, 88);
        expect(records.single.success, true);
      },
    );

    test('does not store real IP or browsing content columns', () {
      final columns = database.smartProxyProbeRecords.$columns
          .map((column) => column.$name)
          .toSet();

      expect(columns, isNot(contains('ip')));
      expect(columns, isNot(contains('real_ip')));
      expect(columns, isNot(contains('host')));
      expect(columns, isNot(contains('content')));
      expect(columns, containsAll(['profile_id', 'country_code', 'delay_ms']));
    });

    test('deletes expired probe records', () async {
      final now = DateTime(2026, 6, 13, 12);
      await database.smartProxyProbeRecordsDao.put(
        _record(
          profileId: 'p1',
          countryCode: 'JP',
          proxyName: 'old',
          delayMs: 100,
          createdAt: now.subtract(const Duration(days: 20)),
        ),
      );
      await database.smartProxyProbeRecordsDao.put(
        _record(
          profileId: 'p1',
          countryCode: 'JP',
          proxyName: 'fresh',
          delayMs: 100,
          createdAt: now.subtract(const Duration(days: 1)),
        ),
      );

      final deleted = await database.smartProxyProbeRecordsDao.deleteBefore(
        now.subtract(const Duration(days: 14)),
      );
      final records = await database.smartProxyProbeRecordsDao.queryWindow(
        profileId: 'p1',
        countryCode: 'JP',
        since: now.subtract(const Duration(days: 30)),
      );

      expect(deleted, 1);
      expect(records.single.proxyName, 'fresh');
    });

    test('uses persisted history when building recommendations', () async {
      final now = DateTime(2026, 6, 13, 12);
      const current = SmartProxyCandidate(
        profileId: 'p1',
        groupName: 'Auto',
        proxyName: 'JP Current',
        countryCode: 'JP',
      );
      const backup = SmartProxyCandidate(
        profileId: 'p1',
        groupName: 'Auto',
        proxyName: 'JP Backup',
        countryCode: 'JP',
      );
      final repository = SmartProxyProbeRepository(
        database.smartProxyProbeRecordsDao,
        clock: () => now,
      );
      await repository.put(
        SmartProxyProbeSample.delay(
          candidate: current,
          eventType: SmartProxyProbeEventType.applyModeProbe,
          delayMs: -1,
          createdAt: now.subtract(const Duration(minutes: 3)),
        ),
      );
      await repository.put(
        SmartProxyProbeSample.delay(
          candidate: current,
          eventType: SmartProxyProbeEventType.applyModeProbe,
          delayMs: -1,
          createdAt: now.subtract(const Duration(minutes: 2)),
        ),
      );
      await repository.put(
        SmartProxyProbeSample.delay(
          candidate: backup,
          eventType: SmartProxyProbeEventType.backgroundProbe,
          delayMs: 92,
          createdAt: now.subtract(const Duration(minutes: 1)),
        ),
      );

      final recommendation = await repository.recommend(
        SmartProxyRecommendationRequest(
          policy: SmartProxyPolicy.daily,
          currentCandidate: current,
          candidates: [current, backup],
          sessionSamples: [],
          now: now,
        ),
        const SmartProxyScorer(),
      );

      expect(recommendation.decision, SmartProxyDecisionType.fastFailover);
      expect(recommendation.recommended?.candidate.proxyName, 'JP Backup');
    });

    test('creates idx_probe_created_at index, batches putAll, and throttles retention pruning', () async {
      final indexes = await database
          .customSelect("PRAGMA index_list('smart_proxy_probe_records')")
          .get();
      final indexNames = indexes.map((r) => r.read<String>('name')).toSet();
      expect(indexNames, contains('idx_probe_created_at'));

      var fakeNow = DateTime(2026, 6, 13, 12, 0);
      final repository = SmartProxyProbeRepository(
        database.smartProxyProbeRecordsDao,
        clock: () => fakeNow,
      );
      const candidate = SmartProxyCandidate(
        profileId: 'p-batch',
        groupName: 'Auto',
        proxyName: 'US-01',
        countryCode: 'US',
      );

      // Seed an expired 20-day-old row directly in DAO after initial batch triggers first prune
      await repository.putAll([
        SmartProxyProbeSample.delay(
          candidate: candidate,
          eventType: SmartProxyProbeEventType.manualTest,
          delayMs: 65,
          createdAt: fakeNow,
        ),
        SmartProxyProbeSample.delay(
          candidate: candidate,
          eventType: SmartProxyProbeEventType.manualTest,
          delayMs: 71,
          createdAt: fakeNow.add(const Duration(seconds: 1)),
        ),
      ]);

      await database.smartProxyProbeRecordsDao.put(
        _record(
          profileId: 'p-batch',
          countryCode: 'US',
          proxyName: 'expired-within-throttle',
          delayMs: 120,
          createdAt: fakeNow.subtract(const Duration(days: 20)),
        ),
      );

      // Within 15-minute throttle window, putAll does not re-scan/delete
      fakeNow = fakeNow.add(const Duration(minutes: 5));
      await repository.putAll([
        SmartProxyProbeSample.delay(
          candidate: candidate,
          eventType: SmartProxyProbeEventType.manualTest,
          delayMs: 68,
          createdAt: fakeNow,
        ),
      ]);
      final withinThrottle = await database.smartProxyProbeRecordsDao
          .queryWindow(
            profileId: 'p-batch',
            countryCode: 'US',
            since: fakeNow.subtract(const Duration(days: 30)),
          );
      expect(
        withinThrottle.any((r) => r.proxyName == 'expired-within-throttle'),
        isTrue,
      );

      // Past 15-minute throttle window, next write prunes expired rows cleanly
      fakeNow = fakeNow.add(const Duration(minutes: 16));
      await repository.putAll([
        SmartProxyProbeSample.delay(
          candidate: candidate,
          eventType: SmartProxyProbeEventType.manualTest,
          delayMs: 64,
          createdAt: fakeNow,
        ),
      ]);
      final afterWindow = await database.smartProxyProbeRecordsDao.queryWindow(
        profileId: 'p-batch',
        countryCode: 'US',
        since: fakeNow.subtract(const Duration(days: 30)),
      );
      expect(
        afterWindow.any((r) => r.proxyName == 'expired-within-throttle'),
        isFalse,
      );
      expect(afterWindow, hasLength(4));
    });
  });
}

SmartProxyProbeRecordsCompanion _record({
  required String profileId,
  required String countryCode,
  required String proxyName,
  required int delayMs,
  required DateTime createdAt,
}) {
  return SmartProxyProbeRecordsCompanion.insert(
    profileId: profileId,
    groupName: 'Auto',
    proxyName: proxyName,
    countryCode: countryCode,
    eventType: 'manualTest',
    delayMs: Value(delayMs),
    success: delayMs >= 0,
    createdAt: createdAt,
    testUrl: const Value('https://cp.cloudflare.com/generate_204'),
  );
}
