import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/theme.dart';
import 'package:fl_clash/custom/custom.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CockpitTestProfiles extends Profiles {
  @override
  List<Profile> build() => [Profile.normal(label: 'SSRDOG').copyWith(id: 1)];
}

Widget _wrapHome(ProviderContainer container, Size size) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: true),
        child: Builder(
          builder: (ctx) {
            globalState.measure = Measure.of(ctx, 1.0);
            globalState.theme = CommonTheme.of(ctx, 1.0);
            return const BeginnerHomeView();
          },
        ),
      ),
    ),
  );
}

void main() {
  group('Minimalist BeginnerHomeView & Novice Navigation', () {
    test('novicePrimaryPageLabels exposes 4 core tabs and pro toggle starts collapsed', () {
      expect(
        novicePrimaryPageLabels,
        equals({
          PageLabel.home,
          PageLabel.aiShield,
          PageLabel.profiles,
          PageLabel.tools,
        }),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(proNavigationExpandedProvider), isFalse);
      container.read(proNavigationExpandedProvider.notifier).toggle();
      expect(container.read(proNavigationExpandedProvider), isTrue);
      container.read(proNavigationExpandedProvider.notifier).setExpanded(false);
      expect(container.read(proNavigationExpandedProvider), isFalse);
    });

    testWidgets(
      'Master Hero switches idle daily/deep mode, expands pro nav on Custom, and explains domestic split-tunneling',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1200, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer(
          overrides: [
            isStartProvider.overrideWith((_) => false),
            currentProfileIdProvider.overrideWithBuild((_, _) => 1),
            profilesProvider.overrideWith(_CockpitTestProfiles.new),
            beginnerHomeProvider.overrideWithBuild(
              (_, _) => const BeginnerHomeProps(
                onboardingDismissed: true,
                profiles: {
                  '1': BeginnerProfilePreset(
                    daily: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'SG-Fast-01',
                      countryCode: 'SG',
                    ),
                    deep: BeginnerProxyTarget(
                      groupName: 'PROXY',
                      proxyName: 'US-Deep-01',
                      countryCode: 'US',
                    ),
                  ),
                },
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        globalState.container = container;

        await tester.pumpWidget(_wrapHome(container, const Size(1200, 900)));
        await tester.pump(const Duration(milliseconds: 300));

        // 1. Default idle gear is Daily Proxy with integrated master button.
        expect(find.text('一键开启日常代理'), findsOneWidget);
        expect(find.text('AI 护航专线'), findsOneWidget);
        expect(find.text('流媒体解锁'), findsOneWidget);
        expect(find.textContaining('SSAFE'), findsNothing);

        // 2. Selecting Deep Proxy while disconnected previews Deep Proxy without popup.
        await tester.tap(find.byKey(const ValueKey('home-mode-segment-deep')));
        await tester.pump();
        expect(find.text('一键开启深度代理'), findsOneWidget);
        expect(find.text('US-Deep-01'), findsOneWidget);

        // 3. Domestic split-tunneling capsule reveals explanation popover on hover without permanent prose clutter.
        final splitCapsule = find.byKey(
          const ValueKey('home-domestic-split-toggle'),
        );
        expect(splitCapsule, findsOneWidget);
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(splitCapsule));
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.textContaining('国内外智能分流守护中'), findsOneWidget);
        await gesture.moveTo(const Offset(2, 2));
        await tester.pump(const Duration(milliseconds: 220));

        // 4. Clicking Custom mode expands Pro sidebar and enters Dashboard.
        await tester.tap(find.byKey(const ValueKey('home-mode-segment-custom')));
        await tester.pump();
        expect(container.read(proNavigationExpandedProvider), isTrue);
        expect(container.read(currentPageLabelProvider), PageLabel.dashboard);
      },
    );

    testWidgets('Minimalist BeginnerHomeView adapts cleanly to narrow viewport without overflow', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final container = ProviderContainer(
        overrides: [
          isStartProvider.overrideWith((_) => true),
          currentProfileIdProvider.overrideWithBuild((_, _) => 1),
          profilesProvider.overrideWith(_CockpitTestProfiles.new),
          beginnerHomeProvider.overrideWithBuild(
            (_, _) => const BeginnerHomeProps(onboardingDismissed: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrapHome(container, const Size(430, 920)));
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(find.text('已连接 · 点击断开'), findsOneWidget);
    });
  });
}
