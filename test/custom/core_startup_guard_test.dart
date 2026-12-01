import 'package:fl_clash/custom/core_startup_guard.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CoreStartupFailure diagnosis (D3)', () {
    test('detects Intel x86_64 host running arm64-only core via arch list', () {
      final failure = CoreStartupFailure.diagnose(
        rawError: 'Core startup failed: StateError: Core exited before IPC connection: 126',
        hostArch: 'x86_64',
        coreArchs: ['arm64'],
      );
      expect(failure.isCpuArchMismatch, isTrue);
      expect(failure.title, contains('Intel (x86_64)'));
      expect(failure.userMessage, contains('Intel 芯片版'));
    });

    test('detects Bad CPU type error message directly', () {
      final failure = CoreStartupFailure.diagnose(
        rawError: 'Core startup failed: ProcessException: Bad CPU type in executable',
        hostArch: 'x86_64',
        coreArchs: const [],
      );
      expect(failure.isCpuArchMismatch, isTrue);
      expect(failure.userMessage, contains('Intel (x86_64)'));
    });

    test('classifies generic startup crash without false arch mismatch when x86_64 slice exists', () {
      final failure = CoreStartupFailure.diagnose(
        rawError: 'Core startup failed: TimeoutException after 0:00:15.000000',
        hostArch: 'x86_64',
        coreArchs: ['x86_64', 'arm64'],
      );
      expect(failure.isCpuArchMismatch, isFalse);
      expect(failure.title, '代理内核未能正常启动');
    });
  });

  testWidgets('CoreStartupErrorBanner renders explicitly when core is disconnected and hides when connected', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(coreStartupFailureProvider.notifier).recordStartupFailure(
      'Core startup failed: ProcessException: Bad CPU type in executable',
      hostArchOverride: 'x86_64',
      coreArchsOverride: const ['arm64'],
    );
    container.read(coreStatusProvider.notifier).value = CoreStatus.disconnected;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: CoreStartupErrorBanner()),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('core-startup-error-banner')), findsOneWidget);
    expect(find.textContaining('Intel (x86_64)'), findsWidgets);
    expect(find.byKey(const ValueKey('core-startup-retry-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('core-startup-download-btn')), findsOneWidget);

    container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
    container.read(coreStartupFailureProvider.notifier).clear();
    await tester.pump();

    expect(find.byKey(const ValueKey('core-startup-error-banner')), findsNothing);
  });
}
