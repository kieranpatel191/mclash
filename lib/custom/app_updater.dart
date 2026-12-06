import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show dirname, join;
import 'package:url_launcher/url_launcher.dart';

import 'morewater_theme.dart';

const String _mclashAppleTeamId = '42M7GZT4B7';
const String _mclashAppIdentifier = 'com.follow.mclash';
const String _mclashCoreIdentifier = 'com.follow.mclash.core';

enum AppUpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  error,
}

typedef ReleaseManifestFetcher = Future<MclashRelease> Function();

typedef ReleaseArtifactDownloader = Future<File> Function({
  required MclashReleaseArtifact artifact,
  required File destinationFile,
  CancelToken? cancelToken,
  void Function(int received, int total)? onProgress,
});

typedef ReleaseInstallerLauncher = Future<bool> Function(File verifiedFile);

class AppUpdatePersistedMeta {
  final int rolloutBucket;
  final String? dismissedVersion;
  final int? lastCheckedEpochMs;

  const AppUpdatePersistedMeta({
    required this.rolloutBucket,
    this.dismissedVersion,
    this.lastCheckedEpochMs,
  });

  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': 1,
    'rolloutBucket': rolloutBucket,
    if (dismissedVersion != null) 'dismissedVersion': dismissedVersion,
    if (lastCheckedEpochMs != null) 'lastCheckedEpochMs': lastCheckedEpochMs,
  };

  factory AppUpdatePersistedMeta.fromJson(
    Map<String, dynamic> json, {
    int? fallbackBucket,
  }) {
    final rawBucket = json['rolloutBucket'];
    final bucket = (rawBucket is int && rawBucket >= 0 && rawBucket < 100)
        ? rawBucket
        : (fallbackBucket ?? Random.secure().nextInt(100));
    final rawDismissed = json['dismissedVersion'];
    final rawChecked = json['lastCheckedEpochMs'];
    return AppUpdatePersistedMeta(
      rolloutBucket: bucket,
      dismissedVersion:
          rawDismissed is String && rawDismissed.trim().isNotEmpty
          ? rawDismissed.trim()
          : null,
      lastCheckedEpochMs: rawChecked is int && rawChecked > 0
          ? rawChecked
          : null,
    );
  }
}

class AppUpdateLocalStore {
  static File _stateFile(String homeDir) =>
      File(join(homeDir, 'update-state.json'));

  static AppUpdatePersistedMeta loadSync(
    String homeDir, {
    int? overrideBucket,
  }) {
    if (homeDir.trim().isEmpty) {
      return AppUpdatePersistedMeta(
        rolloutBucket: overrideBucket ?? Random.secure().nextInt(100),
      );
    }
    final file = _stateFile(homeDir);
    try {
      if (file.existsSync()) {
        final raw = file.readAsStringSync();
        final decoded = json.decode(raw);
        if (decoded is Map) {
          final parsed = AppUpdatePersistedMeta.fromJson(
            Map<String, dynamic>.from(decoded),
            fallbackBucket: overrideBucket,
          );
          if (overrideBucket != null &&
              parsed.rolloutBucket != overrideBucket) {
            return AppUpdatePersistedMeta(
              rolloutBucket: overrideBucket,
              dismissedVersion: parsed.dismissedVersion,
              lastCheckedEpochMs: parsed.lastCheckedEpochMs,
            );
          }
          return parsed;
        }
      }
    } catch (_) {}
    final fresh = AppUpdatePersistedMeta(
      rolloutBucket: overrideBucket ?? Random.secure().nextInt(100),
    );
    saveSync(homeDir, fresh);
    return fresh;
  }

  static void saveSync(
    String homeDir,
    AppUpdatePersistedMeta meta,
  ) {
    if (homeDir.trim().isEmpty) return;
    try {
      final target = _stateFile(homeDir);
      target.parent.createSync(recursive: true);
      final tmp = File('${target.path}.tmp-$pid');
      tmp.writeAsStringSync('${json.encode(meta.toJson())}\n', flush: true);
      tmp.renameSync(target.path);
    } catch (_) {}
  }
}

String readInstalledMclashVersion() {
  try {
    final info = globalState.packageInfo;
    if (info.version.trim().isNotEmpty) {
      final build = info.buildNumber.trim();
      return build.isEmpty
          ? info.version.trim()
          : '${info.version.trim()}+$build';
    }
  } catch (_) {}
  return '0.9.25+2026120606';
}

/// Resolves the outer `.app` bundle path when running inside a standard macOS app bundle
/// (e.g. `/Applications/Mclash.app/Contents/MacOS/mclash` -> `/Applications/Mclash.app`).
String? resolveRunningMacosAppBundlePath({String? executablePathOverride}) {
  final execPath = executablePathOverride ?? Platform.resolvedExecutable;
  final normalized = execPath.replaceAll(r'\', '/');
  if (!normalized.startsWith('/')) return null;
  final markerIdx = normalized.indexOf('.app/Contents/MacOS/');
  if (markerIdx <= 0) return null;
  final bundlePath = normalized.substring(0, markerIdx + 4);
  if (bundlePath.startsWith('/Volumes/')) {
    // Running from a mounted read-only DMG volume — do not hot-swap in place.
    return null;
  }
  return bundlePath;
}

bool _isWritableDirectorySync(String dirPath) {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return false;
  final probe = File(
    join(dirPath, '.mclash-write-probe-$pid-${DateTime.now().microsecondsSinceEpoch}'),
  );
  try {
    probe.writeAsBytesSync(const <int>[], flush: false);
    probe.deleteSync();
    return true;
  } catch (_) {
    try {
      if (probe.existsSync()) probe.deleteSync();
    } catch (_) {}
    return false;
  }
}

bool canHotSwapCurrentMacosBundle({String? executablePathOverride}) {
  if (!Platform.isMacOS) return false;
  final bundlePath = resolveRunningMacosAppBundlePath(
    executablePathOverride: executablePathOverride,
  );
  if (bundlePath == null) return false;
  final parentDir = dirname(bundlePath);
  return _isWritableDirectorySync(parentDir);
}

Future<bool> verifyMacosBundleAppleDeveloperSignature(
  String appBundlePath, {
  Future<ProcessResult> Function(String executable, List<String> arguments)?
  processRunner,
}) async {
  final run = processRunner ?? Process.run;
  const appReq =
      '=identifier "$_mclashAppIdentifier" and anchor apple generic and '
      'certificate leaf[field.1.2.840.113635.100.6.1.13] exists and '
      'certificate leaf[subject.OU] = "$_mclashAppleTeamId"';
  const coreReq =
      '=identifier "$_mclashCoreIdentifier" and anchor apple generic and '
      'certificate leaf[field.1.2.840.113635.100.6.1.13] exists and '
      'certificate leaf[subject.OU] = "$_mclashAppleTeamId"';

  final deepVerify = await run('/usr/bin/codesign', <String>[
    '--verify',
    '--deep',
    '--strict',
    appBundlePath,
  ]);
  if (deepVerify.exitCode != 0) return false;

  final appDesignation = await run('/usr/bin/codesign', <String>[
    '--test-requirement',
    appReq,
    appBundlePath,
  ]);
  if (appDesignation.exitCode != 0) return false;

  final corePath = join(appBundlePath, 'Contents', 'MacOS', 'FlClashCore');
  if (await FileSystemEntity.isLink(corePath) || !await File(corePath).exists()) {
    return false;
  }
  final coreDesignation = await run('/usr/bin/codesign', <String>[
    '--test-requirement',
    coreReq,
    corePath,
  ]);
  return coreDesignation.exitCode == 0;
}

const String macosAtomicHotSwapPosixScript = r'''
target="$1"
staged="$2"
stage_root="$3"
old_pid="$4"
i=0
while [ "$i" -lt 60 ] && kill -0 "$old_pid" 2>/dev/null; do
  sleep 0.2
  i=$((i + 1))
done
if kill -0 "$old_pid" 2>/dev/null; then
  rm -rf -- "$stage_root" 2>/dev/null || true
  exit 1
fi
backup="${target}.rollback-$$"
rm -rf -- "$backup" 2>/dev/null || true
if [ -d "$target" ]; then
  mv -- "$target" "$backup" || { rm -rf -- "$stage_root" 2>/dev/null || true; exit 1; }
fi
if /usr/bin/ditto "$staged" "$target"; then
  /usr/bin/xattr -dr com.apple.quarantine "$target" 2>/dev/null || true
  rm -rf -- "$backup" "$stage_root" 2>/dev/null || true
  /usr/bin/open -n "$target" >/dev/null 2>&1 || true
  exit 0
else
  rm -rf -- "$target" 2>/dev/null || true
  if [ -d "$backup" ]; then
    mv -- "$backup" "$target" 2>/dev/null || true
  fi
  rm -rf -- "$stage_root" 2>/dev/null || true
  exit 1
fi
''';

Future<bool> launchMacosHotSwapFromVerifiedZip({
  required File verifiedZip,
  required String targetAppBundlePath,
  Future<ProcessResult> Function(String executable, List<String> arguments)?
  processRunner,
  Future<void> Function(
    String executable,
    List<String> arguments,
  )?
  detachedSpawner,
  void Function()? requestGracefulExit,
}) async {
  final run = processRunner ?? Process.run;
  final updatesDir = verifiedZip.parent;
  try {
    await for (final entity in updatesDir.list(followLinks: false)) {
      final base = entity.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull;
      if (base != null && base.startsWith('hotswap-stage-')) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
  } catch (_) {}

  final stageDir = Directory(
    join(
      updatesDir.path,
      'hotswap-stage-$pid-${DateTime.now().millisecondsSinceEpoch}',
    ),
  );
  await stageDir.create(recursive: true);

  final extractRes = await run('/usr/bin/ditto', <String>[
    '-x',
    '-k',
    verifiedZip.path,
    stageDir.path,
  ]);
  if (extractRes.exitCode != 0) {
    try {
      await stageDir.delete(recursive: true);
    } catch (_) {}
    throw const FormatException('解压更新包失败，已中止升级');
  }

  final stagedAppPath = join(stageDir.path, 'Mclash.app');
  if (await FileSystemEntity.isLink(stagedAppPath) ||
      !await Directory(stagedAppPath).exists()) {
    try {
      await stageDir.delete(recursive: true);
    } catch (_) {}
    throw const FormatException('更新压缩包结构异常，已安全拦截');
  }

  final signatureOk = await verifyMacosBundleAppleDeveloperSignature(
    stagedAppPath,
    processRunner: run,
  );
  if (!signatureOk) {
    try {
      await stageDir.delete(recursive: true);
    } catch (_) {}
    try {
      await verifiedZip.delete();
    } catch (_) {}
    throw const FormatException('更新包 Apple Developer ID 签名校验未通过，已安全拦截');
  }

  final spawn =
      detachedSpawner ??
      (String exe, List<String> args) async {
        await Process.start(exe, args, mode: ProcessStartMode.detached);
      };
  await spawn('/bin/sh', <String>[
    '-c',
    macosAtomicHotSwapPosixScript,
    'mclash-hotswap',
    targetAppBundlePath,
    stagedAppPath,
    stageDir.path,
    '$pid',
  ]);

  if (requestGracefulExit != null) {
    requestGracefulExit();
  } else {
    Future<void>.delayed(const Duration(milliseconds: 240), () {
      unawaited(
        globalState.container.read(systemActionProvider.notifier).handleExit(true),
      );
    });
  }
  return true;
}

String detectMclashHostArch() {
  if (Platform.isWindows) return 'x86_64';
  if (Platform.isMacOS && !Platform.environment.containsKey('FLUTTER_TEST')) {
    try {
      final res = Process.runSync('/usr/sbin/sysctl', const [
        '-n',
        'hw.optional.arm64',
      ]);
      if (res.exitCode == 0 && res.stdout.toString().trim() == '1') {
        return 'arm64';
      }
    } catch (_) {}
  }
  if (!Platform.environment.containsKey('FLUTTER_TEST')) {
    try {
      final res = Process.runSync('uname', const ['-m']);
      if (res.exitCode == 0) {
        final out = res.stdout.toString().trim();
        if (out.isNotEmpty) return out;
      }
    } catch (_) {}
  }
  return 'arm64';
}

Future<String> computeFileSha256(File file) async {
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString().toLowerCase();
}

Future<bool> _defaultLaunchVerifiedInstaller(File verifiedFile) async {
  final lower = verifiedFile.path.toLowerCase();
  if (Platform.isMacOS) {
    if (lower.endsWith('.zip') && lower.contains('-macos-')) {
      final targetBundle = resolveRunningMacosAppBundlePath();
      if (targetBundle != null && canHotSwapCurrentMacosBundle()) {
        return launchMacosHotSwapFromVerifiedZip(
          verifiedZip: verifiedFile,
          targetAppBundlePath: targetBundle,
        );
      }
      final reveal = await Process.run('/usr/bin/open', [
        '-R',
        verifiedFile.path,
      ]);
      return reveal.exitCode == 0;
    }
    final res = await Process.run('/usr/bin/open', [verifiedFile.path]);
    return res.exitCode == 0;
  }
  if (Platform.isWindows) {
    if (lower.endsWith('.exe')) {
      await Process.start(
        verifiedFile.path,
        const [],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    await Process.start(
      'explorer.exe',
      ['/select,${verifiedFile.path}'],
      mode: ProcessStartMode.detached,
    );
    return true;
  }
  return launchUrl(Uri.file(verifiedFile.parent.path));
}

final appUpdateInstalledVersionProvider = Provider<String>(
  (_) => readInstalledMclashVersion(),
);

final appUpdateHostArchProvider = Provider<String>(
  (_) => detectMclashHostArch(),
);

final appUpdateCanMacosHotSwapProvider = Provider<bool>(
  (_) => canHotSwapCurrentMacosBundle(),
);

final appUpdateRolloutBucketOverrideProvider = Provider<int?>((_) => null);

final appUpdateManifestFetcherProvider = Provider<ReleaseManifestFetcher>(
  (_) => request.fetchLatestReleaseManifest,
);

final appUpdateArtifactDownloaderProvider = Provider<ReleaseArtifactDownloader>(
  (_) => request.downloadVerifiedReleaseArtifact,
);

final appUpdateInstallerLauncherProvider = Provider<ReleaseInstallerLauncher>(
  (_) => _defaultLaunchVerifiedInstaller,
);

final appUpdateHomeDirProvider = Provider<Future<String>>((_) {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return Future<String>.value('');
  }
  return appPath.homeDirPath;
});

class AppUpdateState {
  final AppUpdatePhase phase;
  final String installedVersion;
  final MclashRelease? latestRelease;
  final MclashReleaseArtifact? matchedArtifact;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final String? verifiedFilePath;
  final String? verifiedSha256;
  final String? errorMessage;
  final DateTime? lastCheckedAt;
  final String? dismissedVersion;
  final int rolloutBucket;
  final bool manualCheckRevealed;
  final bool canMacosHotSwap;

  const AppUpdateState({
    this.phase = AppUpdatePhase.idle,
    required this.installedVersion,
    this.latestRelease,
    this.matchedArtifact,
    this.progress = 0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.verifiedFilePath,
    this.verifiedSha256,
    this.errorMessage,
    this.lastCheckedAt,
    this.dismissedVersion,
    this.rolloutBucket = 0,
    this.manualCheckRevealed = false,
    this.canMacosHotSwap = false,
  });

  String get shortInstalledVersion => 'v${installedVersion.split('+').first}';

  String get installedBuildNumber {
    final parts = installedVersion.split('+');
    return parts.length > 1 ? parts.last : '';
  }

  bool get hasUpdate {
    final release = latestRelease;
    if (release == null) return false;
    return utils.compareVersions(release.version, installedVersion) > 0;
  }

  MclashUpdateUrgency get effectiveUrgency {
    final release = latestRelease;
    if (!hasUpdate || release == null) return MclashUpdateUrgency.normal;
    return release.effectiveUrgencyFor(
      installedVersion,
      compareVersions: utils.compareVersions,
    );
  }

  bool get isCriticalUpdate =>
      hasUpdate && effectiveUrgency == MclashUpdateUrgency.critical;

  bool get isSilentUpdate =>
      hasUpdate && effectiveUrgency == MclashUpdateUrgency.silent;

  bool get isCurrentReleaseDismissed {
    final release = latestRelease;
    if (!hasUpdate || release == null) return false;
    if (isCriticalUpdate) return false;
    return dismissedVersion != null && dismissedVersion == release.version;
  }

  bool get isEligibleForRollout {
    final release = latestRelease;
    if (!hasUpdate || release == null) return false;
    if (manualCheckRevealed) return true;
    return release.isEligibleForAutoRollout(
      rolloutBucket,
      installedVersion: installedVersion,
      compareVersions: utils.compareVersions,
    );
  }

  /// Whether the subtle top-right ambient pill / tray menu item should light up.
  /// Respects per-version dismissal and staged rollout percentages without ever
  /// hiding the update inside the explicit Update Center sheet.
  bool get hasVisibleUpdate {
    if (!hasUpdate) return false;
    if (phase == AppUpdatePhase.downloading ||
        phase == AppUpdatePhase.readyToInstall) {
      return true;
    }
    if (isCurrentReleaseDismissed) return false;
    return isEligibleForRollout;
  }

  bool get isMacosHotSwapArtifact =>
      canMacosHotSwap &&
      matchedArtifact != null &&
      matchedArtifact!.isMacosAppArchive;

  bool get canDirectDownload {
    final art = matchedArtifact;
    return hasUpdate &&
        art != null &&
        art.sha256 != null &&
        art.sha256!.length == 64;
  }

  AppUpdateState copyWith({
    AppUpdatePhase? phase,
    String? installedVersion,
    MclashRelease? latestRelease,
    MclashReleaseArtifact? matchedArtifact,
    bool clearArtifact = false,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    String? verifiedFilePath,
    bool clearVerifiedFile = false,
    String? verifiedSha256,
    String? errorMessage,
    bool clearError = false,
    DateTime? lastCheckedAt,
    String? dismissedVersion,
    bool clearDismissedVersion = false,
    int? rolloutBucket,
    bool? manualCheckRevealed,
    bool? canMacosHotSwap,
  }) {
    return AppUpdateState(
      phase: phase ?? this.phase,
      installedVersion: installedVersion ?? this.installedVersion,
      latestRelease: latestRelease ?? this.latestRelease,
      matchedArtifact: clearArtifact
          ? null
          : (matchedArtifact ?? this.matchedArtifact),
      progress: progress ?? this.progress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      verifiedFilePath: clearVerifiedFile
          ? null
          : (verifiedFilePath ?? this.verifiedFilePath),
      verifiedSha256: clearVerifiedFile
          ? null
          : (verifiedSha256 ?? this.verifiedSha256),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      dismissedVersion: clearDismissedVersion
          ? null
          : (dismissedVersion ?? this.dismissedVersion),
      rolloutBucket: rolloutBucket ?? this.rolloutBucket,
      manualCheckRevealed: manualCheckRevealed ?? this.manualCheckRevealed,
      canMacosHotSwap: canMacosHotSwap ?? this.canMacosHotSwap,
    );
  }
}

final appUpdateProvider = NotifierProvider<AppUpdateNotifier, AppUpdateState>(
  AppUpdateNotifier.new,
);

class AppUpdateNotifier extends Notifier<AppUpdateState> {
  Future<MclashRelease?>? _inFlightCheck;
  Future<AppUpdatePersistedMeta>? _metaLoadFuture;
  CancelToken? _downloadCancelToken;
  Timer? _periodicTimer;
  Timer? _startupSettleTimer;
  Timer? _resumeSettleTimer;
  bool _disposed = false;

  @override
  AppUpdateState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _periodicTimer?.cancel();
      _startupSettleTimer?.cancel();
      _resumeSettleTimer?.cancel();
      _downloadCancelToken?.cancel('disposed');
    });
    final bucketOverride = ref.watch(appUpdateRolloutBucketOverrideProvider);
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _periodicTimer = Timer.periodic(const Duration(hours: 6), (_) {
        if (_disposed) return;
        if (ref.read(appSettingProvider).autoCheckUpdate &&
            state.phase != AppUpdatePhase.downloading) {
          unawaited(checkForUpdate(silent: true));
        }
      });
    }
    unawaited(_ensureMetaLoaded());
    return AppUpdateState(
      installedVersion: ref.watch(appUpdateInstalledVersionProvider),
      rolloutBucket: bucketOverride ?? 0,
      canMacosHotSwap: ref.watch(appUpdateCanMacosHotSwapProvider),
    );
  }

  Future<AppUpdatePersistedMeta> _ensureMetaLoaded() {
    if (_metaLoadFuture != null) return _metaLoadFuture!;
    final future = () async {
      final homeDir = await ref.read(appUpdateHomeDirProvider);
      final overrideBucket = ref.read(appUpdateRolloutBucketOverrideProvider);
      final meta = AppUpdateLocalStore.loadSync(
        homeDir,
        overrideBucket: overrideBucket,
      );
      if (!_disposed) {
        state = state.copyWith(
          rolloutBucket: meta.rolloutBucket,
          dismissedVersion: meta.dismissedVersion,
          clearDismissedVersion: meta.dismissedVersion == null,
          lastCheckedAt:
              state.lastCheckedAt ??
              (meta.lastCheckedEpochMs != null
                  ? DateTime.fromMillisecondsSinceEpoch(
                      meta.lastCheckedEpochMs!,
                    )
                  : null),
        );
      }
      return meta;
    }();
    _metaLoadFuture = future;
    return future;
  }

  void _syncTrayIfMounted() {
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      if (ref.read(initProvider)) {
        ref.read(systemActionProvider.notifier).updateTray();
      }
    } catch (_) {}
  }

  /// Schedules the initial silent update check AFTER the proxy core has initialized
  /// so `:7890` / TUN is warm and startup experiences zero premature timeout or UI jank.
  void scheduleStartupCheck({Duration delay = const Duration(seconds: 8)}) {
    if (_disposed || Platform.environment.containsKey('FLUTTER_TEST')) return;
    _startupSettleTimer?.cancel();
    _startupSettleTimer = Timer(delay, () {
      if (_disposed) return;
      if (!ref.read(appSettingProvider).autoCheckUpdate) return;
      unawaited(checkForUpdate(silent: true));
    });
  }

  /// Opportunistic silent check on wake / app resume when the last check is >= 4 hours old.
  void checkIfStaleOnResume({
    Duration minInterval = const Duration(hours: 4),
    Duration settleDelay = const Duration(seconds: 8),
  }) {
    if (_disposed || Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!ref.read(appSettingProvider).autoCheckUpdate) return;
    if (state.phase == AppUpdatePhase.downloading ||
        state.phase == AppUpdatePhase.checking) {
      return;
    }
    final last = state.lastCheckedAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return;
    }
    _resumeSettleTimer?.cancel();
    _resumeSettleTimer = Timer(settleDelay, () {
      if (_disposed || !ref.read(appSettingProvider).autoCheckUpdate) return;
      unawaited(checkForUpdate(silent: true));
    });
  }

  Future<void> dismissCurrentVersion() async {
    final release = state.latestRelease;
    if (release == null) return;
    final meta = await _ensureMetaLoaded();
    final homeDir = await ref.read(appUpdateHomeDirProvider);
    final updated = AppUpdatePersistedMeta(
      rolloutBucket: meta.rolloutBucket,
      dismissedVersion: release.version,
      lastCheckedEpochMs:
          state.lastCheckedAt?.millisecondsSinceEpoch ?? meta.lastCheckedEpochMs,
    );
    _metaLoadFuture = Future.value(updated);
    AppUpdateLocalStore.saveSync(homeDir, updated);
    if (!_disposed) {
      state = state.copyWith(dismissedVersion: release.version);
      _syncTrayIfMounted();
    }
  }

  Future<void> restoreCurrentVersionReminder() async {
    final meta = await _ensureMetaLoaded();
    final homeDir = await ref.read(appUpdateHomeDirProvider);
    final updated = AppUpdatePersistedMeta(
      rolloutBucket: meta.rolloutBucket,
      dismissedVersion: null,
      lastCheckedEpochMs:
          state.lastCheckedAt?.millisecondsSinceEpoch ?? meta.lastCheckedEpochMs,
    );
    _metaLoadFuture = Future.value(updated);
    AppUpdateLocalStore.saveSync(homeDir, updated);
    if (!_disposed) {
      state = state.copyWith(clearDismissedVersion: true);
      _syncTrayIfMounted();
    }
  }

  Future<MclashRelease?> checkForUpdate({bool silent = false}) async {
    if (state.phase == AppUpdatePhase.downloading) {
      return state.latestRelease;
    }
    if (!silent) {
      request.invalidateReleaseManifestCache();
    }
    if (_inFlightCheck != null) {
      if (!silent && !state.manualCheckRevealed && !_disposed) {
        state = state.copyWith(manualCheckRevealed: true);
        _syncTrayIfMounted();
      }
      return _inFlightCheck!;
    }
    final completer = Completer<MclashRelease?>();
    _inFlightCheck = completer.future;
    final prevRelease = state.latestRelease;
    final prevVisible = state.hasVisibleUpdate;
    if (!silent || prevRelease == null) {
      state = state.copyWith(
        phase: AppUpdatePhase.checking,
        clearError: true,
        manualCheckRevealed: !silent ? true : state.manualCheckRevealed,
      );
    }
    try {
      await _ensureMetaLoaded();
      if (_disposed) {
        completer.complete(null);
        return null;
      }
      final fetch = ref.read(appUpdateManifestFetcherProvider);
      final release = await fetch();
      if (_disposed || state.phase == AppUpdatePhase.downloading) {
        completer.complete(state.latestRelease);
        return state.latestRelease;
      }
      final installed = ref.read(appUpdateInstalledVersionProvider);
      final hostArch = ref.read(appUpdateHostArchProvider);
      final preferHotSwapZip = ref.read(appUpdateCanMacosHotSwapProvider);
      final isNewer = utils.compareVersions(release.version, installed) > 0;
      final matched = release.artifactForArch(
        hostArch,
        preferInPlaceArchive: preferHotSwapZip,
      );

      // Check if already downloaded & verified on disk (even across app restarts!)
      String? existingVerifiedPath;
      String? existingVerifiedSha;
      if (isNewer && matched?.sha256 != null && matched!.sha256!.length == 64) {
        if (state.verifiedFilePath != null &&
            state.verifiedSha256 == matched.sha256) {
          final f = File(state.verifiedFilePath!);
          if (f.existsSync()) {
            existingVerifiedPath = f.path;
            existingVerifiedSha = matched.sha256;
          }
        }
        if (existingVerifiedPath == null) {
          try {
            final homeDir = await ref.read(appUpdateHomeDirProvider);
            if (homeDir.trim().isNotEmpty) {
              final candidate = File(
                join(homeDir, 'temp', 'updates', matched.fileName),
              );
              if (candidate.existsSync()) {
                final diskSha = Platform.environment.containsKey('FLUTTER_TEST')
                    ? sha256
                          .convert(candidate.readAsBytesSync())
                          .toString()
                          .toLowerCase()
                    : await computeFileSha256(candidate);
                if (diskSha == matched.sha256!.toLowerCase()) {
                  existingVerifiedPath = candidate.path;
                  existingVerifiedSha = diskSha;
                }
              }
            }
          } catch (_) {}
        }
      }

      if (_disposed || state.phase == AppUpdatePhase.downloading) {
        completer.complete(isNewer ? release : null);
        return isNewer ? release : null;
      }

      // Re-read latest persisted meta AFTER network/hash awaits so concurrent
      // user dismissal or reminder restoration is never overwritten.
      final latestMeta = await _ensureMetaLoaded();
      if (_disposed || state.phase == AppUpdatePhase.downloading) {
        completer.complete(isNewer ? release : null);
        return isNewer ? release : null;
      }
      final now = DateTime.now();
      final homeDir = await ref.read(appUpdateHomeDirProvider);
      if (_disposed || state.phase == AppUpdatePhase.downloading) {
        completer.complete(isNewer ? release : null);
        return isNewer ? release : null;
      }
      final updatedMeta = AppUpdatePersistedMeta(
        rolloutBucket: latestMeta.rolloutBucket,
        dismissedVersion: latestMeta.dismissedVersion,
        lastCheckedEpochMs: now.millisecondsSinceEpoch,
      );
      _metaLoadFuture = Future.value(updatedMeta);
      AppUpdateLocalStore.saveSync(homeDir, updatedMeta);

      state = state.copyWith(
        installedVersion: installed,
        latestRelease: release,
        matchedArtifact: matched,
        clearArtifact: matched == null,
        phase: !isNewer
            ? AppUpdatePhase.upToDate
            : (existingVerifiedPath != null
                  ? AppUpdatePhase.readyToInstall
                  : AppUpdatePhase.available),
        verifiedFilePath: existingVerifiedPath,
        verifiedSha256: existingVerifiedSha,
        clearVerifiedFile: existingVerifiedPath == null,
        clearError: true,
        lastCheckedAt: now,
        rolloutBucket: latestMeta.rolloutBucket,
        dismissedVersion: latestMeta.dismissedVersion,
        clearDismissedVersion: latestMeta.dismissedVersion == null,
        manualCheckRevealed: !silent ? true : state.manualCheckRevealed,
        canMacosHotSwap: preferHotSwapZip,
      );
      if (state.hasVisibleUpdate != prevVisible) {
        _syncTrayIfMounted();
      }
      completer.complete(isNewer ? release : null);
      return isNewer ? release : null;
    } catch (e) {
      if (!_disposed && state.phase != AppUpdatePhase.downloading) {
        if (silent) {
          state = state.copyWith(
            phase: prevRelease == null
                ? AppUpdatePhase.idle
                : (state.hasUpdate
                      ? AppUpdatePhase.available
                      : AppUpdatePhase.upToDate),
          );
        } else {
          state = state.copyWith(
            phase: AppUpdatePhase.error,
            errorMessage: '无法连接更新服务器，请检查网络或稍后重试',
          );
        }
      }
      completer.complete(null);
      return null;
    } finally {
      _inFlightCheck = null;
    }
  }

  void cancelDownload() {
    _downloadCancelToken?.cancel('user_cancelled');
    _downloadCancelToken = null;
    if (!_disposed && state.hasUpdate) {
      state = state.copyWith(
        phase: AppUpdatePhase.available,
        progress: 0,
        receivedBytes: 0,
        clearError: true,
      );
    }
  }

  Future<bool> downloadAndInstall({bool autoLaunch = true}) async {
    if (state.phase == AppUpdatePhase.downloading) return false;
    final artifact = state.matchedArtifact;
    if (!state.hasUpdate ||
        artifact == null ||
        artifact.sha256 == null ||
        artifact.sha256!.length != 64) {
      await launchUrl(MclashRelease.website);
      return false;
    }

    final token = CancelToken();
    _downloadCancelToken = token;
    final expectedTotal = artifact.sizeBytes ?? 0;
    state = state.copyWith(
      phase: AppUpdatePhase.downloading,
      progress: 0,
      receivedBytes: 0,
      totalBytes: expectedTotal,
      clearError: true,
      clearVerifiedFile: true,
    );

    try {
      final homeDir = await ref.read(appUpdateHomeDirProvider);
      final updatesDir = Directory(join(homeDir, 'temp', 'updates'));
      await updatesDir.create(recursive: true);
      final targetFile = File(join(updatesDir.path, artifact.fileName));

      // Fast path: if targetFile already exists on disk with exact SHA-256, reuse it!
      if (await targetFile.exists()) {
        final cachedSha = await computeFileSha256(targetFile);
        if (_disposed) return false;
        if (cachedSha == artifact.sha256!.toLowerCase()) {
          final size = await targetFile.length();
          if (_disposed) return false;
          state = state.copyWith(
            phase: AppUpdatePhase.readyToInstall,
            progress: 1.0,
            receivedBytes: size,
            totalBytes: size,
            verifiedFilePath: targetFile.path,
            verifiedSha256: cachedSha,
            clearError: true,
          );
          _syncTrayIfMounted();
          if (autoLaunch) {
            return await launchVerifiedInstaller();
          }
          return true;
        }
        try {
          await targetFile.delete();
        } catch (_) {}
      }
      if (_disposed) return false;

      var lastUiTick = DateTime.fromMillisecondsSinceEpoch(0);
      final downloader = ref.read(appUpdateArtifactDownloaderProvider);
      final verifiedFile = await downloader(
        artifact: artifact,
        destinationFile: targetFile,
        cancelToken: token,
        onProgress: (received, total) {
          if (_disposed || token.isCancelled) return;
          final now = DateTime.now();
          final effectiveTotal = total > 0 ? total : expectedTotal;
          final isDone = effectiveTotal > 0 && received >= effectiveTotal;
          if (!isDone &&
              now.difference(lastUiTick) < const Duration(milliseconds: 80)) {
            return;
          }
          lastUiTick = now;
          final pct = effectiveTotal > 0
              ? (received / effectiveTotal).clamp(0.0, 1.0)
              : 0.0;
          state = state.copyWith(
            phase: AppUpdatePhase.downloading,
            progress: pct,
            receivedBytes: received,
            totalBytes: effectiveTotal,
          );
        },
      );

      if (_disposed) return false;
      final finalSize = await verifiedFile.length();
      if (_disposed) return false;
      state = state.copyWith(
        phase: AppUpdatePhase.readyToInstall,
        progress: 1.0,
        receivedBytes: finalSize,
        totalBytes: finalSize,
        verifiedFilePath: verifiedFile.path,
        verifiedSha256: artifact.sha256!.toLowerCase(),
        clearError: true,
      );
      _syncTrayIfMounted();
      if (autoLaunch) {
        return await launchVerifiedInstaller();
      }
      return true;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        if (!_disposed) {
          state = state.copyWith(
            phase: AppUpdatePhase.available,
            progress: 0,
            receivedBytes: 0,
            clearError: true,
          );
        }
        return false;
      }
      if (!_disposed) {
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          errorMessage: '下载安装包中断，请重试或前往官网下载',
        );
      }
      return false;
    } on FormatException catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          errorMessage: e.message,
        );
      }
      return false;
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          errorMessage: '下载或校验失败：$e',
        );
      }
      return false;
    } finally {
      if (identical(_downloadCancelToken, token)) {
        _downloadCancelToken = null;
      }
    }
  }

  Future<bool> launchVerifiedInstaller() async {
    final path = state.verifiedFilePath;
    final expectedSha = state.verifiedSha256;
    if (path == null || expectedSha == null || expectedSha.length != 64) {
      return false;
    }
    final file = File(path);
    if (!await file.exists()) {
      if (_disposed) return false;
      state = state.copyWith(
        phase: state.hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.idle,
        clearVerifiedFile: true,
        errorMessage: '本地安装包已被清理，请重新点击下载',
      );
      return false;
    }
    // Re-verify SHA-256 right before execution to defeat any TOCTOU file swap
    final actualSha = await computeFileSha256(file);
    if (_disposed) return false;
    if (actualSha != expectedSha.toLowerCase()) {
      try {
        await file.delete();
      } catch (_) {}
      if (!_disposed) {
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          clearVerifiedFile: true,
          errorMessage: '安装包完整性复检未通过（SHA-256 不匹配），已安全拦截并清理',
        );
      }
      return false;
    }

    try {
      final launcher = ref.read(appUpdateInstallerLauncherProvider);
      final isZipArchive =
          file.path.toLowerCase().endsWith('.zip') &&
          file.path.toLowerCase().contains('-macos-');
      final isHotSwapZip = isZipArchive && state.canMacosHotSwap;
      final ok = await launcher(file);
      if (ok && !_disposed) {
        globalState.showNotifier(
          Platform.isMacOS
              ? (isHotSwapZip
                    ? 'Apple 开发者签名与 SHA-256 校验通过 · 正在原位升级并自动重启 Mclash…'
                    : (isZipArchive
                          ? 'SHA-256 校验通过 · 已在 Finder 定位更新包'
                          : 'SHA-256 校验通过 · 已挂载 DMG：请先退出当前 Mclash（菜单栏图标右键退出），再拖入 Applications 覆盖安装'))
              : 'SHA-256 校验通过 · 已启动覆盖升级程序（自动清理旧残留缓存并保留全部订阅）',
        );
      }
      return ok;
    } on FormatException catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          clearVerifiedFile: true,
          errorMessage: e.message,
        );
      }
      return false;
    } catch (e) {
      if (!_disposed) {
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          errorMessage: '启动安装程序失败：$e',
        );
      }
      return false;
    }
  }
}

String _formatMegabytes(int bytes) {
  if (bytes <= 0) return '0.0 MB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

Future<void> showAppUpdateSheet(
  BuildContext context, {
  bool triggerCheckIfIdle = true,
}) async {
  final navContext = Navigator.maybeOf(context) != null
      ? context
      : globalState.navigatorKey.currentContext;
  if (navContext == null || !navContext.mounted) return;
  final container = ProviderScope.containerOf(navContext, listen: false);
  final current = container.read(appUpdateProvider);
  if (triggerCheckIfIdle &&
      (current.phase == AppUpdatePhase.idle ||
          current.phase == AppUpdatePhase.error)) {
    unawaited(container.read(appUpdateProvider.notifier).checkForUpdate());
  }
  await showDialog<void>(
    context: navContext,
    builder: (dialogCtx) {
      final theme = MorewaterTheme.of(dialogCtx);
      return Dialog(
        backgroundColor: theme.backgroundAlt,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: theme.line),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
            child: AppUpdateCenterPanel(
              showCloseButton: true,
              onClose: () => Navigator.of(dialogCtx).pop(),
            ),
          ),
        ),
      );
    },
  );
}

/// Non-intrusive, Cursor/Linear-grade ambient top-right update micro-pill.
///
/// - Renders `SizedBox.shrink()` when [showWhenUpToDate] is `false` and no update
///   is currently eligible to show (respecting per-version dismissal & staged rollout).
/// - Runs a single 850ms specular arrival sweep when a new version state first appears,
///   then settles completely static (`0.0%` steady-state CPU/GPU).
class MorewaterAmbientUpdatePill extends ConsumerWidget {
  final bool showWhenUpToDate;
  final bool compact;
  final Key? pillKey;

  const MorewaterAmbientUpdatePill({
    super.key,
    this.showWhenUpToDate = false,
    this.compact = false,
    this.pillKey,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MorewaterTheme.of(context);
    final update = ref.watch(appUpdateProvider);
    final release = update.latestRelease;
    final visible = update.hasVisibleUpdate;

    if (!visible && !showWhenUpToDate) {
      return const SizedBox.shrink();
    }

    const amber = Color(0xFFE6B86A);
    const emerald = Color(0xFF5CD6B9);
    const tabular = <FontFeature>[FontFeature.tabularFigures()];

    final latestShort = release?.shortVersion ?? '';
    final pct = (update.progress * 100).round();

    final (
      String labelText,
      Color accentColor,
      bool showDot,
      IconData? leadingIcon,
    ) = switch (update.phase) {
      AppUpdatePhase.readyToInstall => (
        compact
            ? 'v$latestShort 就绪'
            : (update.isMacosHotSwapArtifact
                  ? '重启升至 v$latestShort'
                  : '安装 v$latestShort'),
        emerald,
        false,
        Icons.north_rounded,
      ),
      AppUpdatePhase.downloading => (
        compact ? '$pct%' : '更新中 $pct%',
        theme.glow,
        false,
        Icons.south_rounded,
      ),
      _ when visible && update.isCriticalUpdate => (
        compact ? '建议升级' : '建议升级 v$latestShort',
        amber,
        true,
        null,
      ),
      _ when visible && update.isSilentUpdate => (
        update.shortInstalledVersion,
        emerald,
        true,
        null,
      ),
      _ when visible => (
        compact ? 'v$latestShort' : '有更新 v$latestShort',
        theme.glow,
        true,
        null,
      ),
      _ => (update.shortInstalledVersion, theme.muted, false, null),
    };

    final sizeBytes = update.matchedArtifact?.sizeBytes;
    final sizeSuffix = (sizeBytes != null && sizeBytes > 0)
        ? '（${_formatMegabytes(sizeBytes)}）'
        : '';
    final popoverTitle = switch (update.phase) {
      AppUpdatePhase.readyToInstall =>
        'v$latestShort 已通过 SHA-256 校验$sizeSuffix',
      AppUpdatePhase.downloading => '正在校验下载 v$latestShort（$pct%）',
      _ when visible && update.isCriticalUpdate =>
        '重要稳定版更新 · v$latestShort$sizeSuffix',
      _ when visible => '发现新版本 · v$latestShort$sizeSuffix',
      _ => '版本与自动更新中心',
    };
    final popoverMessage = visible && release != null
        ? '✨ ${release.effectiveHeadline}\n点击打开更新面板，保留全部订阅与配置一键升级。'
        : '当前已安装 ${update.shortInstalledVersion}，点击可手动检查更新或管理自动提醒。';

    final arrivalKey = ValueKey<String>(
      'ambient-pill-${release?.version ?? "idle"}-${update.phase.name}',
    );

    return MorewaterHoverPopover(
      title: popoverTitle,
      message: popoverMessage,
      preferBelow: true,
      targetAnchor: Alignment.bottomRight,
      followerAnchor: Alignment.topRight,
      child: TweenAnimationBuilder<double>(
        key: arrivalKey,
        tween: Tween<double>(begin: visible ? 0.0 : 1.0, end: 1.0),
        duration: const Duration(milliseconds: 850),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) {
          final arrivalBoost = visible ? (1.0 - t) * 0.32 : 0.0;
          return Material(
            color: Colors.transparent,
            child: InkWell(
              key: pillKey,
              borderRadius: BorderRadius.circular(999),
              onTap: () => showAppUpdateSheet(context),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 9 : 11,
                  vertical: compact ? 4 : 5,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: visible
                        ? <Color>[
                            accentColor.withValues(
                              alpha: 0.14 + arrivalBoost * 0.4,
                            ),
                            theme.panel.withValues(alpha: 0.92),
                          ]
                        : <Color>[theme.panel, theme.panel],
                  ),
                  border: Border.all(
                    color: visible
                        ? accentColor.withValues(alpha: 0.44 + arrivalBoost)
                        : theme.line,
                    width: 0.9,
                  ),
                ),
                child: child,
              ),
            ),
          );
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leadingIcon != null) ...[
              Icon(leadingIcon, size: 12.5, color: accentColor),
              const SizedBox(width: 4),
            ] else if (showDot) ...[
              Container(
                width: 5.5,
                height: 5.5,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                labelText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: visible ? theme.ink : theme.soft,
                  fontSize: compact ? 11.2 : 11.8,
                  fontWeight: visible ? FontWeight.w600 : FontWeight.w500,
                  letterSpacing: -0.1,
                  fontFeatures: tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AppUpdateCenterPanel extends ConsumerWidget {
  final bool showCloseButton;
  final VoidCallback? onClose;
  final bool showAcknowledgements;

  const AppUpdateCenterPanel({
    super.key,
    this.showCloseButton = false,
    this.onClose,
    this.showAcknowledgements = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MorewaterTheme.of(context);
    final update = ref.watch(appUpdateProvider);
    final autoCheck = ref.watch(
      appSettingProvider.select((s) => s.autoCheckUpdate),
    );
    final notifier = ref.read(appUpdateProvider.notifier);
    final release = update.latestRelease;
    final artifact = update.matchedArtifact;
    const tabular = <FontFeature>[FontFeature.tabularFigures()];

    final (String badgeText, MorewaterCapsuleTone badgeTone, bool badgeDot) =
        switch (update.phase) {
          AppUpdatePhase.checking => (
            '正在检查更新...',
            MorewaterCapsuleTone.idle,
            false,
          ),
          AppUpdatePhase.downloading => (
            '正在下载 ${(update.progress * 100).round()}%',
            MorewaterCapsuleTone.active,
            true,
          ),
          AppUpdatePhase.readyToInstall => (
            'SHA-256 已校验就绪',
            MorewaterCapsuleTone.aqua,
            true,
          ),
          AppUpdatePhase.error => (
            '检查或下载受阻',
            MorewaterCapsuleTone.warn,
            true,
          ),
          _ =>
            update.hasUpdate
                ? (
                    update.isCriticalUpdate
                        ? '建议立即升级 v${release!.shortVersion}'
                        : '发现新版本 v${release!.shortVersion}',
                    update.isCriticalUpdate
                        ? MorewaterCapsuleTone.warn
                        : MorewaterCapsuleTone.active,
                    true,
                  )
                : ('已是最新版本', MorewaterCapsuleTone.aqua, true),
        };

    final notesLines = (release?.notes ?? '')
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                'assets/images/morewater_icon.png',
                width: 48,
                height: 48,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Mclash',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      MorewaterStateCapsule(
                        key: const ValueKey('update-panel-status-capsule'),
                        label: badgeText,
                        tone: badgeTone,
                        busy: update.phase == AppUpdatePhase.checking,
                        showIndicator: badgeDot,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    update.installedBuildNumber.isEmpty
                        ? '当前已安装版本 ${update.shortInstalledVersion}'
                        : '当前已安装版本 ${update.shortInstalledVersion}（构建号 ${update.installedBuildNumber}）',
                    style: TextStyle(
                      color: theme.muted,
                      fontSize: 12.5,
                      fontFeatures: tabular,
                    ),
                  ),
                ],
              ),
            ),
            if (showCloseButton)
              IconButton(
                onPressed: onClose,
                tooltip: '关闭',
                icon: Icon(Icons.close_rounded, color: theme.muted, size: 20),
              ),
          ],
        ),
        const SizedBox(height: 16),

        // Release notes / status container
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: update.hasUpdate
                  ? theme.glow.withValues(alpha: 0.34)
                  : theme.line,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (update.hasUpdate && release != null) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '最新版本 v${release.shortVersion}（${release.version}）',
                        style: TextStyle(
                          color: theme.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: tabular,
                        ),
                      ),
                    ),
                    if (artifact?.sizeBytes != null && artifact!.sizeBytes! > 0)
                      Text(
                        _formatMegabytes(artifact.sizeBytes!),
                        style: TextStyle(
                          color: theme.muted,
                          fontSize: 12,
                          fontFeatures: tabular,
                        ),
                      ),
                  ],
                ),
                if (artifact?.platform != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    '自动匹配当前设备架构：${artifact!.platform}'
                    '${update.isMacosHotSwapArtifact ? " · 免拖 DMG 原位热替换" : ""}',
                    style: TextStyle(color: theme.soft, fontSize: 12),
                  ),
                ],
                if (release.effectiveHeadline.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: (update.isCriticalUpdate ? theme.sand : theme.glow)
                          .withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: (update.isCriticalUpdate
                                ? theme.sand
                                : theme.glow)
                            .withValues(alpha: 0.28),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          update.isCriticalUpdate
                              ? Icons.bolt_rounded
                              : Icons.auto_awesome_rounded,
                          size: 14.5,
                          color: update.isCriticalUpdate
                              ? theme.sand
                              : theme.glow,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            release.effectiveHeadline,
                            style: TextStyle(
                              color: theme.ink,
                              fontSize: 12.3,
                              fontWeight: FontWeight.w600,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (notesLines.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 168),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final line in notesLines)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                line,
                                style: TextStyle(
                                  color: theme.soft,
                                  fontSize: 12.5,
                                  height: 1.48,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ] else if (update.phase == AppUpdatePhase.checking) ...[
                Text(
                  '正在从官方发布源 mclash.morewater.top 获取签名版本清单...',
                  style: TextStyle(color: theme.soft, fontSize: 13, height: 1.5),
                ),
              ] else ...[
                Text(
                  '当前客户端与官方稳定通道保持同步。升级覆盖安装时，所有订阅配置、节点测速记录与 AI 护航策略均物理隔离保留，并会在首次启动时自动自愈清理历史 Fake-IP 脏缓存。',
                  style: TextStyle(color: theme.soft, fontSize: 12.8, height: 1.5),
                ),
              ],
              if (update.phase == AppUpdatePhase.downloading ||
                  update.phase == AppUpdatePhase.readyToInstall) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    key: const ValueKey('update-download-progress-bar'),
                    value: update.phase == AppUpdatePhase.readyToInstall
                        ? 1.0
                        : (update.totalBytes > 0 ? update.progress : null),
                    minHeight: 7,
                    backgroundColor: theme.line,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      update.phase == AppUpdatePhase.readyToInstall
                          ? theme.aqua
                          : theme.glow,
                    ),
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        update.phase == AppUpdatePhase.readyToInstall
                            ? 'SHA-256 校验通过（${update.verifiedSha256?.substring(0, 12) ?? ''}…）'
                            : '已下载 ${_formatMegabytes(update.receivedBytes)}'
                                  '${update.totalBytes > 0 ? ' / ${_formatMegabytes(update.totalBytes)}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: update.phase == AppUpdatePhase.readyToInstall
                              ? theme.aqua
                              : theme.soft,
                          fontSize: 11.8,
                          fontFeatures: tabular,
                        ),
                      ),
                    ),
                    Text(
                      '${(update.progress * 100).round()}%',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
              ],
              if (update.errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  update.errorMessage!,
                  style: TextStyle(
                    color: theme.sand,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Action buttons
        Wrap(
          spacing: 10,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => launchUrl(MclashRelease.website),
              icon: Icon(Icons.open_in_new_rounded, size: 16, color: theme.soft),
              label: Text(
                '打开独立下载站',
                style: TextStyle(color: theme.soft, fontSize: 12.5),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (update.phase == AppUpdatePhase.downloading)
                  OutlinedButton(
                    key: const ValueKey('update-cancel-download-btn'),
                    onPressed: notifier.cancelDownload,
                    child: const Text('取消下载'),
                  )
                else ...[
                  if (update.hasUpdate &&
                      !update.isCriticalUpdate &&
                      update.phase != AppUpdatePhase.readyToInstall)
                    update.isCurrentReleaseDismissed
                        ? TextButton(
                            key: const ValueKey('update-restore-reminder-btn'),
                            onPressed: notifier.restoreCurrentVersionReminder,
                            child: Text(
                              '已静音此版提醒 · 恢复',
                              style: TextStyle(
                                color: theme.muted,
                                fontSize: 12.2,
                              ),
                            ),
                          )
                        : TextButton(
                            key: const ValueKey('update-dismiss-version-btn'),
                            onPressed: () async {
                              await notifier.dismissCurrentVersion();
                              if (onClose != null) {
                                onClose!();
                              }
                            },
                            child: Text(
                              '暂不提醒此版本',
                              style: TextStyle(
                                color: theme.muted,
                                fontSize: 12.2,
                              ),
                            ),
                          ),
                  OutlinedButton(
                    key: const ValueKey('update-manual-check-btn'),
                    onPressed: update.phase == AppUpdatePhase.checking
                        ? null
                        : () => notifier.checkForUpdate(silent: false),
                    child: Text(update.hasUpdate ? '重新检查' : '检查更新'),
                  ),
                  if (update.hasUpdate)
                    FilledButton.icon(
                      key: const ValueKey('update-download-install-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.glow,
                        foregroundColor: const Color(0xFF051822),
                      ),
                      onPressed: () {
                        if (update.phase == AppUpdatePhase.readyToInstall) {
                          notifier.launchVerifiedInstaller();
                        } else if (update.canDirectDownload) {
                          notifier.downloadAndInstall(autoLaunch: true);
                        } else {
                          launchUrl(MclashRelease.website);
                        }
                      },
                      icon: Icon(
                        update.phase == AppUpdatePhase.readyToInstall
                            ? (update.isMacosHotSwapArtifact
                                  ? Icons.restart_alt_rounded
                                  : Icons.install_desktop_rounded)
                            : Icons.download_rounded,
                        size: 17,
                      ),
                      label: Text(
                        update.phase == AppUpdatePhase.readyToInstall
                            ? (Platform.isMacOS
                                  ? (update.isMacosHotSwapArtifact
                                        ? '立即重启完成升级'
                                        : '挂载安装包')
                                  : '运行安装程序')
                            : (update.canDirectDownload
                                  ? (update.isMacosHotSwapArtifact
                                        ? '一键下载并重启升级'
                                        : '直接下载并校验安装')
                                  : '前往官网下载'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Divider(height: 1, color: theme.line),
        const SizedBox(height: 8),

        // Auto-check toggle right in place
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '启动与后台自动检查新版本',
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '有新版本时仅在右上角亮起微胶囊轻提示，绝不弹窗打断或强制断网',
                    style: TextStyle(color: theme.muted, fontSize: 11.8),
                  ),
                ],
              ),
            ),
            Switch(
              key: const ValueKey('update-auto-check-switch'),
              value: autoCheck,
              onChanged: (value) {
                ref
                    .read(appSettingProvider.notifier)
                    .update((s) => s.copyWith(autoCheckUpdate: value));
                if (value && update.phase == AppUpdatePhase.idle) {
                  unawaited(notifier.checkForUpdate(silent: true));
                }
              },
            ),
          ],
        ),
        if (showAcknowledgements) ...[
          const SizedBox(height: 12),
          Divider(height: 1, color: theme.line),
          const SizedBox(height: 12),
          Text(
            '基于 FlClash 与 mihomo 定制加固 · 感谢 JUNE2 与 ARUE',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.muted, fontSize: 12),
          ),
        ],
      ],
    );
  }
}
