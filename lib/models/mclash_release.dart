import 'dart:io';

enum MclashUpdateUrgency {
  silent,
  normal,
  critical;

  static MclashUpdateUrgency fromWire(Object? raw) {
    if (raw is! String) return MclashUpdateUrgency.normal;
    return switch (raw.trim().toLowerCase()) {
      'silent' || 'quiet' || 'low' => MclashUpdateUrgency.silent,
      'critical' || 'urgent' || 'security' => MclashUpdateUrgency.critical,
      _ => MclashUpdateUrgency.normal,
    };
  }

  String get wireValue => name;
}

class MclashReleaseArtifact {
  final Uri url;
  final String fileName;
  final String? label;
  final String? platform;
  final int? sizeBytes;
  final String? sha256;

  const MclashReleaseArtifact({
    required this.url,
    required this.fileName,
    this.label,
    this.platform,
    this.sizeBytes,
    this.sha256,
  });

  bool get isMacosAppArchive {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.zip') && lower.contains('-macos-');
  }
}

class MclashRelease {
  static final website = Uri.parse('https://mclash.morewater.top/');
  static final manifest = website.resolve('latest.json');
  static final githubLatestManifest = Uri.parse(
    'https://github.com/kieranpatel191/mclash/releases/latest/download/latest.json',
  );
  static final _sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');
  static final _versionPattern = RegExp(r'^\d+\.\d+\.\d+[-+]\d+$');
  static const _validArtifactSuffixes = <String>[
    '-macos-arm64.dmg',
    '-macos-x64.dmg',
    '-macos-universal.dmg',
    '-macos-arm64.zip',
    '-macos-x64.zip',
    '-macos-universal.zip',
    '-windows-x64-setup.exe',
    '-windows-x64-portable.zip',
  ];

  final String version;
  final String notes;
  final String headline;
  final MclashUpdateUrgency urgency;
  final int rollout;
  final String? minSafeVersion;
  final List<Uri> artifactUrls;
  final List<MclashReleaseArtifact> artifacts;

  const MclashRelease({
    required this.version,
    required this.notes,
    this.headline = '',
    this.urgency = MclashUpdateUrgency.normal,
    this.rollout = 100,
    this.minSafeVersion,
    this.artifactUrls = const [],
    this.artifacts = const [],
  });

  String get shortVersion => version.split('+').first;

  String get dashVersion => version.replaceFirst('+', '-');

  static Uri githubReleaseAssetUri(String version, String fileName) {
    final dash = version.replaceFirst('+', '-');
    return Uri.parse(
      'https://github.com/kieranpatel191/mclash/releases/download/v$dash/$fileName',
    );
  }

  String get effectiveHeadline {
    final trimmed = headline.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return deriveHeadlineFromNotes(notes, shortVersion: shortVersion);
  }

  static String deriveHeadlineFromNotes(
    String rawNotes, {
    String? shortVersion,
  }) {
    final lines = rawNotes
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      return shortVersion != null && shortVersion.isNotEmpty
          ? 'Mclash v$shortVersion 性能优化与体验升级'
          : '性能优化与稳定性升级';
    }
    var first = lines.first;
    first = first.replaceFirst(
      RegExp(r'^v?\d+\.\d+\.\d+(?:[-+]\d+)?\s*[：:\-—·]\s*'),
      '',
    );
    first = first.replaceFirst(RegExp(r'^\d+[\.、\)]\s*'), '');
    first = first.replaceAll(RegExp(r'[。；;！!]+$'), '').trim();
    if (first.runes.length > 54) {
      first = '${String.fromCharCodes(first.runes.take(52))}…';
    }
    return first;
  }

  MclashUpdateUrgency effectiveUrgencyFor(
    String installedVersion, {
    required int Function(String a, String b) compareVersions,
  }) {
    if (urgency == MclashUpdateUrgency.critical) {
      return MclashUpdateUrgency.critical;
    }
    final minSafe = minSafeVersion;
    if (minSafe != null &&
        minSafe.isNotEmpty &&
        compareVersions(minSafe, installedVersion) > 0) {
      return MclashUpdateUrgency.critical;
    }
    return urgency;
  }

  bool isEligibleForAutoRollout(
    int bucket, {
    required String installedVersion,
    required int Function(String a, String b) compareVersions,
  }) {
    if (effectiveUrgencyFor(
          installedVersion,
          compareVersions: compareVersions,
        ) ==
        MclashUpdateUrgency.critical) {
      return true;
    }
    if (rollout >= 100) return true;
    if (rollout <= 0) return false;
    final normalizedBucket = ((bucket % 100) + 100) % 100;
    return normalizedBucket < rollout;
  }

  MclashReleaseArtifact? artifactForArch(
    String hostArch, {
    bool? isWindowsOverride,
    bool preferInPlaceArchive = false,
  }) {
    final candidates = artifacts.isNotEmpty
        ? artifacts
        : [
            for (final u in artifactUrls)
              MclashReleaseArtifact(
                url: u,
                fileName: u.pathSegments.isEmpty ? '' : u.pathSegments.last,
              ),
          ];
    final isWin = isWindowsOverride ?? Platform.isWindows;
    if (isWin) {
      for (final item in candidates) {
        if (item.url.path.endsWith('-windows-x64-setup.exe')) return item;
      }
      for (final item in candidates) {
        if (item.url.path.endsWith('-windows-x64-portable.zip')) return item;
      }
      return null;
    }
    final normalized = hostArch.trim().toLowerCase();
    final wantX64 = normalized == 'x86_64' || normalized == 'amd64';
    final archSlug = wantX64 ? 'x64' : 'arm64';
    final orderedSuffixes = preferInPlaceArchive
        ? <String>[
            '-macos-$archSlug.zip',
            '-macos-universal.zip',
            '-macos-$archSlug.dmg',
            '-macos-universal.dmg',
          ]
        : <String>[
            '-macos-$archSlug.dmg',
            '-macos-universal.dmg',
            '-macos-$archSlug.zip',
            '-macos-universal.zip',
          ];
    for (final suffix in orderedSuffixes) {
      for (final item in candidates) {
        if (item.url.path.endsWith(suffix)) return item;
      }
    }
    return null;
  }

  Uri downloadUrlForArch(String hostArch) {
    return artifactForArch(hostArch)?.url ?? website;
  }

  factory MclashRelease.fromJson(Map<String, dynamic> data) {
    if (data['project'] != 'mclash' || data['channel'] != 'stable') {
      throw const FormatException('Unexpected release identity');
    }
    final version = data['version'];
    if (version is! String || !_versionPattern.hasMatch(version)) {
      throw const FormatException('Invalid Mclash version');
    }
    final downloads = data['downloads'];
    if (downloads is! List || downloads.isEmpty) {
      throw const FormatException('Release has no downloads');
    }
    final validatedUrls = <Uri>[];
    final parsedArtifacts = <MclashReleaseArtifact>[];
    for (final download in downloads.whereType<Map>()) {
      final rawUrl = download['url'];
      if (rawUrl is! String ||
          rawUrl.contains('..') ||
          rawUrl.contains(r'\')) {
        continue;
      }
      final url = website.resolve(rawUrl);
      final isOfficialArtifact =
          url.scheme == 'https' &&
          url.host == website.host &&
          url.port == 443 &&
          url.userInfo.isEmpty &&
          url.pathSegments.length >= 4 &&
          !url.pathSegments.contains('..') &&
          !url.pathSegments.contains('.') &&
          url.path.startsWith('/downloads/stable/$version/') &&
          _validArtifactSuffixes.any(url.path.endsWith);
      if (!isOfficialArtifact) continue;

      final urlFileName = url.pathSegments.last;
      final rawFile = download['file'];
      if (rawFile != null) {
        if (rawFile is! String || rawFile.trim() != urlFileName) {
          throw const FormatException('Invalid release artifact file name');
        }
      }
      final fileName = urlFileName;
      if (fileName.contains('/') ||
          fileName.contains(r'\') ||
          fileName.contains('..') ||
          !_validArtifactSuffixes.any(fileName.endsWith)) {
        throw const FormatException('Invalid release artifact file name');
      }

      final rawSha = download['sha256'];
      String? normalizedSha;
      if (rawSha != null) {
        if (rawSha is! String || !_sha256Pattern.hasMatch(rawSha.trim())) {
          throw const FormatException('Invalid release artifact sha256');
        }
        normalizedSha = rawSha.trim().toLowerCase();
      }
      final rawSize = download['size'];
      final sizeBytes = rawSize is int && rawSize > 0 ? rawSize : null;

      validatedUrls.add(url);
      parsedArtifacts.add(
        MclashReleaseArtifact(
          url: url,
          fileName: fileName,
          label: download['label'] is String
              ? download['label'] as String
              : null,
          platform: download['platform'] is String
              ? download['platform'] as String
              : null,
          sizeBytes: sizeBytes,
          sha256: normalizedSha,
        ),
      );
    }
    if (validatedUrls.isEmpty) {
      throw const FormatException('Release has no official desktop artifact');
    }
    final normalizedVersion = version.replaceFirst('-', '+');
    final notesText = data['notes'] is String ? data['notes'] as String : '';
    final rawHeadline = data['headline'] is String
        ? (data['headline'] as String).trim()
        : '';
    final rawRollout = data['rollout'];
    final parsedRollout = rawRollout is num && rawRollout.isFinite
        ? rawRollout.round().clamp(0, 100)
        : 100;
    final rawMinSafe = data['minSafeVersion'];
    final normalizedMinSafe =
        rawMinSafe is String && _versionPattern.hasMatch(rawMinSafe.trim())
        ? rawMinSafe.trim().replaceFirst('-', '+')
        : null;

    return MclashRelease(
      version: normalizedVersion,
      notes: notesText,
      headline: rawHeadline,
      urgency: MclashUpdateUrgency.fromWire(data['urgency']),
      rollout: parsedRollout,
      minSafeVersion: normalizedMinSafe,
      artifactUrls: validatedUrls,
      artifacts: parsedArtifacts,
    );
  }
}
