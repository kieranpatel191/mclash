import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/mclash_release.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show join;
import 'package:url_launcher/url_launcher.dart';

import 'morewater_theme.dart';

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

String readInstalledMclashVersion() {
  try {
    final info = globalState.packageInfo;
    if (info.version.trim().isNotEmpty) {
      final build = info.buildNumber.trim();
      return build.isEmpty ? info.version.trim() : '${info.version.trim()}+$build';
    }
  } catch (_) {}
  return '0.9.18+2026120402';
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

final appUpdateManifestFetcherProvider = Provider<ReleaseManifestFetcher>(
  (_) => request.fetchLatestReleaseManifest,
);

final appUpdateArtifactDownloaderProvider = Provider<ReleaseArtifactDownloader>(
  (_) => request.downloadVerifiedReleaseArtifact,
);

final appUpdateInstallerLauncherProvider = Provider<ReleaseInstallerLauncher>(
  (_) => _defaultLaunchVerifiedInstaller,
);

final appUpdateHomeDirProvider = Provider<Future<String>>(
  (_) => appPath.homeDirPath,
);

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
    );
  }
}

final appUpdateProvider =
    NotifierProvider<AppUpdateNotifier, AppUpdateState>(AppUpdateNotifier.new);

class AppUpdateNotifier extends Notifier<AppUpdateState> {
  Future<MclashRelease?>? _inFlightCheck;
  CancelToken? _downloadCancelToken;
  Timer? _periodicTimer;
  bool _disposed = false;

  @override
  AppUpdateState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _periodicTimer?.cancel();
      _downloadCancelToken?.cancel('disposed');
    });
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      _periodicTimer = Timer.periodic(const Duration(hours: 6), (_) {
        if (_disposed) return;
        if (ref.read(appSettingProvider).autoCheckUpdate &&
            state.phase != AppUpdatePhase.downloading) {
          unawaited(checkForUpdate(silent: true));
        }
      });
    }
    return AppUpdateState(
      installedVersion: ref.watch(appUpdateInstalledVersionProvider),
    );
  }

  Future<MclashRelease?> checkForUpdate({bool silent = false}) async {
    if (state.phase == AppUpdatePhase.downloading) {
      return state.latestRelease;
    }
    if (_inFlightCheck != null) {
      return _inFlightCheck!;
    }
    final completer = Completer<MclashRelease?>();
    _inFlightCheck = completer.future;
    final prevRelease = state.latestRelease;
    if (!silent || prevRelease == null) {
      state = state.copyWith(
        phase: AppUpdatePhase.checking,
        clearError: true,
      );
    }
    try {
      final fetch = ref.read(appUpdateManifestFetcherProvider);
      final release = await fetch();
      if (_disposed) {
        completer.complete(null);
        return null;
      }
      final installed = ref.read(appUpdateInstalledVersionProvider);
      final hostArch = ref.read(appUpdateHostArchProvider);
      final isNewer = utils.compareVersions(release.version, installed) > 0;
      final matched = release.artifactForArch(hostArch);

      // Check if already downloaded & verified on disk from earlier in session
      String? existingVerifiedPath;
      String? existingVerifiedSha;
      if (isNewer &&
          state.verifiedFilePath != null &&
          matched?.sha256 != null &&
          state.verifiedSha256 == matched!.sha256) {
        final f = File(state.verifiedFilePath!);
        if (await f.exists()) {
          existingVerifiedPath = f.path;
          existingVerifiedSha = matched.sha256;
        }
      }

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
        lastCheckedAt: DateTime.now(),
      );
      completer.complete(isNewer ? release : null);
      return isNewer ? release : null;
    } catch (e) {
      if (!_disposed) {
        if (silent && prevRelease != null) {
          state = state.copyWith(
            phase: state.hasUpdate
                ? AppUpdatePhase.available
                : AppUpdatePhase.upToDate,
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
        if (cachedSha == artifact.sha256!.toLowerCase()) {
          final size = await targetFile.length();
          state = state.copyWith(
            phase: AppUpdatePhase.readyToInstall,
            progress: 1.0,
            receivedBytes: size,
            totalBytes: size,
            verifiedFilePath: targetFile.path,
            verifiedSha256: cachedSha,
            clearError: true,
          );
          if (autoLaunch) {
            return await launchVerifiedInstaller();
          }
          return true;
        }
        try {
          await targetFile.delete();
        } catch (_) {}
      }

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
      state = state.copyWith(
        phase: AppUpdatePhase.readyToInstall,
        progress: 1.0,
        receivedBytes: finalSize,
        totalBytes: finalSize,
        verifiedFilePath: verifiedFile.path,
        verifiedSha256: artifact.sha256!.toLowerCase(),
        clearError: true,
      );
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
      state = state.copyWith(
        phase: state.hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.idle,
        clearVerifiedFile: true,
        errorMessage: '本地安装包已被清理，请重新点击下载',
      );
      return false;
    }
    // Re-verify SHA-256 right before execution to defeat any TOCTOU file swap
    final actualSha = await computeFileSha256(file);
    if (actualSha != expectedSha.toLowerCase()) {
      try {
        await file.delete();
      } catch (_) {}
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        clearVerifiedFile: true,
        errorMessage: '安装包完整性复检未通过（SHA-256 不匹配），已安全拦截并清理',
      );
      return false;
    }

    final launcher = ref.read(appUpdateInstallerLauncherProvider);
    final ok = await launcher(file);
    if (ok) {
      globalState.showNotifier(
        Platform.isMacOS
            ? 'SHA-256 校验通过 · 已挂载 DMG：请先退出当前 Mclash（菜单栏图标右键退出），再拖入 Applications 覆盖安装'
            : 'SHA-256 校验通过 · 已启动覆盖升级程序（自动清理旧残留缓存并保留全部订阅）',
      );
    }
    return ok;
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
  final container = ProviderScope.containerOf(context, listen: false);
  final current = container.read(appUpdateProvider);
  if (triggerCheckIfIdle &&
      (current.phase == AppUpdatePhase.idle ||
          current.phase == AppUpdatePhase.error)) {
    unawaited(container.read(appUpdateProvider.notifier).checkForUpdate());
  }
  await showDialog<void>(
    context: context,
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
                    '发现新版本 v${release!.shortVersion}',
                    MorewaterCapsuleTone.active,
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
                    '自动匹配当前设备架构：${artifact!.platform}',
                    style: TextStyle(color: theme.soft, fontSize: 12),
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
                            ? Icons.install_desktop_rounded
                            : Icons.download_rounded,
                        size: 17,
                      ),
                      label: Text(
                        update.phase == AppUpdatePhase.readyToInstall
                            ? (Platform.isMacOS ? '挂载安装包' : '运行安装程序')
                            : (update.canDirectDownload
                                  ? '直接下载并校验安装'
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
                    '有新版本时在首页顶栏亮起小蓝点提醒，绝不静默强制重启断网',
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
