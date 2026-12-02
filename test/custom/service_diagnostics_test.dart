import 'package:fl_clash/common/service_log_buffer.dart';
import 'package:fl_clash/custom/service_diagnostics.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServiceLogBuffer & privacy redaction', () {
    test('classifies TUN, privilege, IPC, app, and core sources accurately', () {
      final buf = ServiceLogBuffer(maxEntries: 5);
      buf.record('[PRIV-AUTH] client authorization failed', level: LogLevel.error);
      buf.record('[TUN] Tun adapter listening at: utun6', level: LogLevel.info);
      buf.record('[APP] IPC Connected', level: LogLevel.info);
      buf.record('[APP] 正在启用深度代理', level: LogLevel.info);
      buf.record('[APP] fullSetup profile=1', level: LogLevel.info);

      final list = buf.entries;
      expect(list[0].source, ServiceLogSource.privilege);
      expect(list[1].source, ServiceLogSource.tun);
      expect(list[2].source, ServiceLogSource.ipc);
      expect(list[3].source, ServiceLogSource.tun);
      expect(list[4].source, ServiceLogSource.app);
      expect(buf.problemCount, 1);

      // Ring buffer eviction
      buf.record('extra entry');
      expect(buf.length, 5);
    });

    test('redacts subscription URLs, secrets, UUIDs, compressed IPv6, userinfo URIs, and OS usernames while keeping local/TUN diagnostics', () {
      const raw =
          'fetch https://alice:Hunter2!@sub.airport-secret.com?sig=abc999 '
          'trojan://pass@node.airport.io:443#US '
          'ipv6 [240e:3b0::1]:443 cf 2606:4700:4700::1111 loopback ::1 ula fdfe:dcba:9876::1 '
          'path /Users/realperson/Downloads/Mclash.app '
          'uuid=550e8400-e29b-41d4-a716-446655440000 password:mySecretPass123 '
          'server 203.0.113.45 local 127.0.0.1:7890 tun 172.19.0.1 dns 198.18.0.2 '
          'check https://www.gstatic.com/generate_204';
      final redacted = ServiceLogBuffer.redactSensitiveText(raw);

      expect(redacted, isNot(contains('abc999')));
      expect(redacted, isNot(contains('alice')));
      expect(redacted, isNot(contains('Hunter2')));
      expect(redacted, isNot(contains('sub.airport-secret.com')));
      expect(redacted, contains('https://<REDACTED_HOST>/<REDACTED_SUBSCRIPTION_PATH>'));
      expect(redacted, contains('trojan://<REDACTED_ENDPOINT>'));
      expect(redacted, isNot(contains('240e:3b0::1')));
      expect(redacted, isNot(contains('2606:4700')));
      expect(redacted, contains('[<REDACTED_IPV6>]:443'));
      expect(redacted, isNot(contains('realperson')));
      expect(redacted, contains('/Users/<USER>/Downloads/Mclash.app'));
      expect(redacted, isNot(contains('550e8400-e29b-41d4-a716-446655440000')));
      expect(redacted, isNot(contains('mySecretPass123')));
      expect(redacted, isNot(contains('203.0.113.45')));
      expect(redacted, contains('<REDACTED_IP>'));
      // Preserves diagnostic local & TUN IPv4/IPv6 addresses
      expect(redacted, contains('::1'));
      expect(redacted, contains('fdfe:dcba:9876::1'));
      expect(redacted, contains('127.0.0.1:7890'));
      expect(redacted, contains('172.19.0.1'));
      expect(redacted, contains('198.18.0.2'));
      expect(redacted, contains('https://www.gstatic.com/generate_204'));
    });

    test('builds structured diagnostic report with hardware and TUN fields', () {
      final snap = ServiceStatusSnapshot(
        generatedAt: DateTime.utc(2026, 12, 1, 18, 30, 0),
        appVersion: '0.9.6+2026120101',
        osSummary: 'macos (15.4)',
        hostArch: 'x86_64',
        cpuBrand: '12th Gen Intel(R) Core(TM) i7-12700KF',
        coreStatus: CoreStatus.connected,
        isStart: true,
        realTunEnable: true,
        configTunEnable: true,
        tunStack: 'gvisor',
        tunDnsMode: 'native (SCDynamicStore)',
        systemProxy: false,
        routingMode: 'rule',
        mixedPort: 7890,
        activeCorePath: '/Library/PrivilegedHelperTools/com.follow.mclash.core',
        isPrivilegedActive: true,
        lastPrivilegedError: null,
        bundledAppArchs: 'x86_64 arm64',
        bundledCoreArchs: 'x86_64',
        helperStatusSummary: 'exists (root:wheel mode=04755, ready=true)',
        utunInterfaces: 'utun4',
        dynamicDnsSummary: '检测到隧道解析器活跃',
        startupFailureDetail: null,
      );

      final fileName = ServiceDiagnostics.buildSuggestedFileName(snap);
      expect(fileName, 'mclash-diag-0.9.6+2026120101-x86_64-20261201-183000.log');

      final buf = ServiceLogBuffer();
      buf.record('[TUN] Tun adapter listening at: utun4');
      final report = snap.buildDiagnosticReport(buf.entries);
      expect(report, contains('12th Gen Intel(R) Core(TM) i7-12700KF'));
      expect(report, contains('已激活 (root/TUN就绪)'));
      expect(report, contains('TUN 实际生效: true'));
      expect(report, contains('[深度TUN] [TUN] Tun adapter listening at: utun4'));
    });
  });
}
