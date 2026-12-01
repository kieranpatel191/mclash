import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

void main() {
  group('SubscriptionInfo', () {
    test(
      'parses subscription-userinfo header and computes remaining traffic',
      () {
        final info = SubscriptionInfo.formHString(
          'upload=100; download=200; total=1000; expire=1700000000',
        );

        expect(info.upload, 100);
        expect(info.download, 200);
        expect(info.total, 1000);
        expect(info.expire, 1700000000);
        expect(info.used, 300);
        expect(info.remaining, 700);
        expect(info.hasTraffic, true);
      },
    );

    test('ignores malformed header parts instead of failing silently', () {
      final info = SubscriptionInfo.formHString(
        'UPLOAD=100; bad-part; download=200; total=250',
      );

      expect(info.upload, 100);
      expect(info.download, 200);
      expect(info.total, 250);
      expect(info.remaining, 0);
    });

    test('treats missing subscription traffic as unsupported', () {
      const info = SubscriptionInfo();

      expect(info.hasTraffic, false);
      expect(info.used, 0);
      expect(info.remaining, 0);
    });
  });
}
