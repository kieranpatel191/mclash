part of 'database.dart';

@DataClassName('SmartProxyProbeRecord')
@TableIndex(
  name: 'idx_probe_profile_country_time',
  columns: {#profileId, #countryCode, #createdAt},
)
@TableIndex(
  name: 'idx_probe_profile_proxy_time',
  columns: {#profileId, #groupName, #proxyName, #createdAt},
)
@TableIndex(
  name: 'idx_probe_created_at',
  columns: {#createdAt},
)
class SmartProxyProbeRecords extends Table {
  @override
  String get tableName => 'smart_proxy_probe_records';

  IntColumn get id => integer().autoIncrement()();

  TextColumn get profileId => text()();

  TextColumn get groupName => text()();

  TextColumn get proxyName => text()();

  TextColumn get countryCode => text()();

  TextColumn get providerName => text().nullable()();

  TextColumn get eventType => text()();

  TextColumn get testUrl => text().nullable()();

  IntColumn get delayMs => integer().nullable()();

  BoolColumn get success => boolean()();

  TextColumn get failureReason => text().nullable()();

  DateTimeColumn get createdAt => dateTime()();
}

@DriftAccessor(tables: [SmartProxyProbeRecords])
class SmartProxyProbeRecordsDao extends DatabaseAccessor<Database>
    with _$SmartProxyProbeRecordsDaoMixin {
  SmartProxyProbeRecordsDao(super.attachedDatabase);

  Future<int> put(SmartProxyProbeRecordsCompanion record) {
    return into(smartProxyProbeRecords).insert(record);
  }

  Future<void> putAll(List<SmartProxyProbeRecordsCompanion> records) async {
    if (records.isEmpty) return;
    await batch((b) {
      b.insertAll(smartProxyProbeRecords, records);
    });
  }

  Future<List<SmartProxyProbeRecord>> queryWindow({
    required String profileId,
    required String countryCode,
    required DateTime since,
    int limit = 500,
  }) {
    return (select(smartProxyProbeRecords)
          ..where(
            (row) =>
                row.profileId.equals(profileId) &
                row.countryCode.equals(countryCode) &
                row.createdAt.isBiggerOrEqualValue(since),
          )
          ..orderBy([
            (row) => OrderingTerm(
              expression: row.createdAt,
              mode: OrderingMode.desc,
            ),
          ])
          ..limit(limit))
        .get();
  }

  Future<int> deleteBefore(DateTime before) {
    return (delete(
      smartProxyProbeRecords,
    )..where((row) => row.createdAt.isSmallerThanValue(before))).go();
  }
}
