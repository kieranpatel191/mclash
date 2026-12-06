import 'package:fl_clash/common/utils.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> manifest() => {
    'project': 'mclash',
    'channel': 'stable',
    'version': '0.9.0-2026100101',
    'notes': 'Upgrade',
    'downloads': [
      {
        'url':
            '/downloads/stable/0.9.0-2026100101/Mclash-0.9.0-2026100101-macos-arm64.dmg',
      },
    ],
  };

  test('official manifest includes the build number in version comparison', () {
    final release = MclashRelease.fromJson(manifest());
    expect(release.version, '0.9.0+2026100101');
    expect(
      utils.compareVersions(release.version, '0.9.0+2026062501'),
      greaterThan(0),
    );
    expect(utils.compareVersions(release.version, release.version), 0);
  });

  test('resolves architecture-matched Intel x64 and Apple Silicon arm64 DMGs', () {
    final dual = MclashRelease.fromJson({
      'project': 'mclash',
      'channel': 'stable',
      'version': '0.9.5-2026113004',
      'notes': 'Intel support',
      'downloads': [
        {
          'url':
              '/downloads/stable/0.9.5-2026113004/Mclash-0.9.5-2026113004-macos-arm64.dmg',
        },
        {
          'url':
              '/downloads/stable/0.9.5-2026113004/Mclash-0.9.5-2026113004-macos-x64.dmg',
        },
      ],
    });
    expect(
      dual.downloadUrlForArch('x86_64').path,
      endsWith('-macos-x64.dmg'),
    );
    expect(
      dual.downloadUrlForArch('arm64').path,
      endsWith('-macos-arm64.dmg'),
    );
  });

  test(
    'rejects another product, channel, invalid version or external artifact',
    () {
      for (final replacement in [
        {'project': 'flclash'},
        {'channel': 'beta'},
        {'version': 'latest'},
        {
          'downloads': [
            {'url': 'https://github.com/releases/client-macos-arm64.dmg'},
          ],
        },
        {
          'downloads': [
            {
              'url':
                  '/downloads/stable/0.9.0-2026100101/Mclash-0.9.0-2026100101-macos-arm64.dmg',
              'file': '../../../Users/victim/evil.dmg',
            },
          ],
        },
        {
          'downloads': [
            {
              'url':
                  '/downloads/stable/0.9.0-2026100101/Mclash-0.9.0-2026100101-macos-arm64.dmg',
              'file': 'payload.command',
            },
          ],
        },
        {'downloads': <Object>[]},
      ]) {
        expect(
          () => MclashRelease.fromJson({...manifest(), ...replacement}),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'parses headline, urgency, rollout, minSafeVersion, and macOS hot-swap .app.zip preference while preserving .dmg default',
    () {
      final rel = MclashRelease.fromJson({
        'project': 'mclash',
        'channel': 'stable',
        'version': '0.9.25-2026120701',
        'notes': '0.9.25：新增右上角三态微胶囊更新与免拖 DMG 原位热升级。\n1. 详细条目一',
        'urgency': 'normal',
        'rollout': 25,
        'minSafeVersion': '0.9.22-2026120601',
        'downloads': [
          {
            'url':
                '/downloads/stable/0.9.25-2026120701/Mclash-0.9.25-2026120701-macos-arm64.dmg',
            'sha256': '1' * 64,
          },
          {
            'url':
                '/downloads/stable/0.9.25-2026120701/Mclash-0.9.25-2026120701-macos-arm64.zip',
            'sha256': '2' * 64,
          },
        ],
      });

      expect(
        rel.effectiveHeadline,
        '新增右上角三态微胶囊更新与免拖 DMG 原位热升级',
      );
      expect(rel.rollout, 25);
      expect(rel.minSafeVersion, '0.9.22+2026120601');

      // Default downloadUrlForArch stays .dmg for backward compatibility
      expect(rel.downloadUrlForArch('arm64').path, endsWith('-macos-arm64.dmg'));
      // Hot-swap mode prefers .app.zip
      final hotSwapArt = rel.artifactForArch(
        'arm64',
        isWindowsOverride: false,
        preferInPlaceArchive: true,
      );
      expect(hotSwapArt?.isMacosAppArchive, isTrue);
      expect(hotSwapArt?.fileName, endsWith('-macos-arm64.zip'));

      // Installed 0.9.24 >= minSafeVersion 0.9.22 -> urgency stays normal, respects 25% rollout
      expect(
        rel.effectiveUrgencyFor(
          '0.9.24+2026120605',
          compareVersions: utils.compareVersions,
        ),
        MclashUpdateUrgency.normal,
      );
      expect(
        rel.isEligibleForAutoRollout(
          24,
          installedVersion: '0.9.24+2026120605',
          compareVersions: utils.compareVersions,
        ),
        isTrue,
      );
      expect(
        rel.isEligibleForAutoRollout(
          25,
          installedVersion: '0.9.24+2026120605',
          compareVersions: utils.compareVersions,
        ),
        isFalse,
      );

      // Installed 0.9.20 < minSafeVersion 0.9.22 -> auto-promotes to critical & bypasses rollout!
      expect(
        rel.effectiveUrgencyFor(
          '0.9.20+2026120404',
          compareVersions: utils.compareVersions,
        ),
        MclashUpdateUrgency.critical,
      );
      expect(
        rel.isEligibleForAutoRollout(
          99,
          installedVersion: '0.9.20+2026120404',
          compareVersions: utils.compareVersions,
        ),
        isTrue,
      );
    },
  );
}
