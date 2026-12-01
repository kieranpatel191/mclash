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
        {'downloads': <Object>[]},
      ]) {
        expect(
          () => MclashRelease.fromJson({...manifest(), ...replacement}),
          throwsFormatException,
        );
      }
    },
  );
}
