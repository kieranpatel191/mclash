import 'package:drift/native.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Database db;
  setUp(() async {
    db = Database(NativeDatabase.memory());
    await db.profilesDao.setAll([
      const Profile(
        id: 1,
        label: 'original',
        autoUpdateDuration: Duration(days: 1),
      ),
    ]);
    await db.scriptsDao.setAll([
      Script(id: 2, label: 'original', lastUpdateTime: DateTime(2026)),
    ]);
    await db.setProfileCustomData(
      1,
      [
        const ProxyGroup(
          id: 3,
          name: 'original',
          type: GroupType.Selector,
          proxies: ['DIRECT'],
        ),
      ],
      [const Rule(id: 4, content: 'example.invalid', ruleTarget: 'DIRECT')],
    );
  });
  tearDown(() => db.close());

  test('compatible restore preserves unrelated rows in every table', () async {
    await db.restore(
      [const Profile(id: 5, autoUpdateDuration: Duration(days: 1))],
      [],
      [],
      [],
      [],
    );
    expect(
      (await db.profilesDao.query().get()).map((p) => p.id),
      containsAll([1, 5]),
    );
    expect((await db.scriptsDao.query().get()).single.id, 2);
    expect((await db.select(db.rules).get()).single.id, 4);
    expect((await db.select(db.profileRuleLinks).get()).single.profileId, 1);
    expect((await db.select(db.proxyGroups).get()).single.id, 3);
  });

  test(
    'compatible restore handles groups-only backups and matching IDs',
    () async {
      await db.restore([], [], [], [], [
        const ProxyGroup(id: 3, name: 'updated', type: GroupType.Selector),
        const ProxyGroup(id: 6, name: 'new', type: GroupType.Selector),
      ]);
      final groups = await db.select(db.proxyGroups).get();
      expect(groups.length, 2);
      expect(groups.singleWhere((g) => g.id == 3).name, 'updated');
      expect((await db.profilesDao.query().get()).single.id, 1);
    },
  );

  test(
    'explicit override replaces all relevant rows including empty tables',
    () async {
      await db.restore([], [], [], [], [], isOverride: true);
      expect(await db.profilesDao.query().get(), isEmpty);
      expect(await db.scriptsDao.query().get(), isEmpty);
      expect(await db.select(db.rules).get(), isEmpty);
      expect(await db.select(db.profileRuleLinks).get(), isEmpty);
      expect(await db.select(db.proxyGroups).get(), isEmpty);
    },
  );
}
