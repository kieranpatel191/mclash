import 'dart:io';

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
}

class MclashRelease {
  static final website = Uri.parse('https://mclash.morewater.top/');
  static final manifest = website.resolve('latest.json');
  static final _sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');
  static const _validArtifactSuffixes = <String>[
    '-macos-arm64.dmg',
    '-macos-x64.dmg',
    '-macos-universal.dmg',
    '-windows-x64-setup.exe',
    '-windows-x64-portable.zip',
  ];

  final String version;
  final String notes;
  final List<Uri> artifactUrls;
  final List<MclashReleaseArtifact> artifacts;

  const MclashRelease({
    required this.version,
    required this.notes,
    this.artifactUrls = const [],
    this.artifacts = const [],
  });

  String get shortVersion => version.split('+').first;

  MclashReleaseArtifact? artifactForArch(
    String hostArch, {
    bool? isWindowsOverride,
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
    final preferredSuffix = wantX64 ? '-macos-x64.dmg' : '-macos-arm64.dmg';
    for (final item in candidates) {
      if (item.url.path.endsWith(preferredSuffix)) return item;
    }
    for (final item in candidates) {
      if (item.url.path.endsWith('-macos-universal.dmg')) return item;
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
    if (version is! String ||
        !RegExp(r'^\d+\.\d+\.\d+[-+]\d+$').hasMatch(version)) {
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
      if (rawUrl is! String) continue;
      final url = website.resolve(rawUrl);
      final isOfficialArtifact =
          url.scheme == 'https' &&
          url.host == website.host &&
          url.port == 443 &&
          url.userInfo.isEmpty &&
          url.path.startsWith('/downloads/stable/$version/') &&
          _validArtifactSuffixes.any(url.path.endsWith);
      if (!isOfficialArtifact) continue;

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
      final rawFile = download['file'];
      final fileName = rawFile is String && rawFile.trim().isNotEmpty
          ? rawFile.trim()
          : url.pathSegments.last;

      validatedUrls.add(url);
      parsedArtifacts.add(
        MclashReleaseArtifact(
          url: url,
          fileName: fileName,
          label: download['label'] is String ? download['label'] as String : null,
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
    return MclashRelease(
      version: version.replaceFirst('-', '+'),
      notes: data['notes'] is String ? data['notes'] as String : '',
      artifactUrls: validatedUrls,
      artifacts: parsedArtifacts,
    );
  }
}
