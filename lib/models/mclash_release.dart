import 'dart:io';

class MclashRelease {
  static final website = Uri.parse('https://mclash.morewater.top/');
  static final manifest = website.resolve('latest.json');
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

  const MclashRelease({
    required this.version,
    required this.notes,
    this.artifactUrls = const [],
  });

  Uri downloadUrlForArch(String hostArch) {
    if (Platform.isWindows) {
      for (final url in artifactUrls) {
        if (url.path.endsWith('-windows-x64-setup.exe')) return url;
      }
      for (final url in artifactUrls) {
        if (url.path.endsWith('-windows-x64-portable.zip')) return url;
      }
      return website;
    }
    final normalized = hostArch.trim().toLowerCase();
    final wantX64 = normalized == 'x86_64' || normalized == 'amd64';
    final preferredSuffix = wantX64 ? '-macos-x64.dmg' : '-macos-arm64.dmg';
    for (final url in artifactUrls) {
      if (url.path.endsWith(preferredSuffix)) return url;
    }
    for (final url in artifactUrls) {
      if (url.path.endsWith('-macos-universal.dmg')) return url;
    }
    return website;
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
      if (isOfficialArtifact) {
        validatedUrls.add(url);
      }
    }
    if (validatedUrls.isEmpty) {
      throw const FormatException('Release has no official desktop artifact');
    }
    return MclashRelease(
      version: version.replaceFirst('-', '+'),
      notes: data['notes'] is String ? data['notes'] as String : '',
      artifactUrls: validatedUrls,
    );
  }
}
