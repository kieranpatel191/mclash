// ignore_for_file: constant_identifier_names

import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter/material.dart';

const appName = 'Mclash';
const appHelperService = 'MclashHelperService';
const coreName = 'clash.meta';
const browserUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
String _secureRandomHex(int byteLength) {
  final rng = Random.secure();
  final buf = StringBuffer();
  for (var i = 0; i < byteLength; i++) {
    buf.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return buf.toString();
}

String _buildPrivateUnixSocketPath() {
  final token = _secureRandomHex(12);
  if (!Platform.environment.containsKey('FLUTTER_TEST')) {
    try {
      String? baseDir;
      final home = Platform.environment['HOME']?.trim() ?? '';
      final xdgRuntime = Platform.environment['XDG_RUNTIME_DIR']?.trim() ?? '';
      if (Platform.isMacOS && home.isNotEmpty) {
        // Store IPC socket under ~/Library/Caches/mclash (mode 0700) rather than
        // DARWIN_USER_TEMP_DIR (/var/folders/.../T), which macOS dirhelper sweeps
        // after multi-hour idle mtime across overnight sleep/wake cycles.
        baseDir = '$home/Library/Caches/mclash';
      } else if (Platform.isLinux) {
        if (xdgRuntime.isNotEmpty) {
          baseDir = '$xdgRuntime/mclash';
        } else if (home.isNotEmpty) {
          baseDir = '$home/.cache/mclash';
        }
      }
      if (baseDir != null) {
        final candidate = '$baseDir/mc_$token.sock';
        // POSIX / XNU sun_path cap is 104 bytes; keep comfortable headroom.
        if (candidate.codeUnits.length <= 96) {
          final dir = Directory(baseDir);
          if (!dir.existsSync()) {
            dir.createSync(recursive: true);
          }
          Process.runSync('/bin/chmod', ['700', baseDir]);
          _sweepStalePrivateSockets(dir, keepName: 'mc_$token.sock');
          return candidate;
        }
      }
    } catch (_) {}
  }
  try {
    final sysTmp = Directory.systemTemp.path;
    final candidate = '$sysTmp/mc_$token.sock';
    // POSIX / XNU sun_path cap is 104 bytes; keep comfortable headroom.
    if (candidate.length <= 96) {
      return candidate;
    }
  } catch (_) {}
  return '/tmp/mc_$token.sock';
}

void _sweepStalePrivateSockets(Directory dir, {required String keepName}) {
  try {
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    for (final entity in dir.listSync(followLinks: false)) {
      final base = entity.uri.pathSegments.lastWhere(
        (s) => s.isNotEmpty,
        orElse: () => '',
      );
      if (base == keepName || !base.startsWith('mc_') || !base.endsWith('.sock')) {
        continue;
      }
      final stat = entity.statSync();
      if (stat.modified.isBefore(cutoff)) {
        try {
          entity.deleteSync();
        } catch (_) {}
      }
    }
  } catch (_) {}
}

const packageName = 'com.follow.clash';
final unixSocketPath = _buildPrivateUnixSocketPath();
final windowsPipeName = '\\\\.\\pipe\\MclashCore_${_secureRandomHex(16)}';
const helperPort = 47895;
const maxTextScale = 1.4;
const minTextScale = 0.8;
final baseInfoEdgeInsets = EdgeInsets.symmetric(
  vertical: 16.mAp,
  horizontal: 16.mAp,
);
final listHeaderPadding = EdgeInsets.only(
  left: 16.mAp,
  right: 8.mAp,
  top: 24.mAp,
  bottom: 8.mAp,
);
const sheetAppBarHeight = 68.0;

const watchExecution = false;

final defaultTextScaleFactor =
    WidgetsBinding.instance.platformDispatcher.textScaleFactor;
const httpTimeoutDuration = Duration(milliseconds: 5000);
const moreDuration = Duration(milliseconds: 100);
const animateDuration = Duration(milliseconds: 100);
const midDuration = Duration(milliseconds: 200);
const commonDuration = Duration(milliseconds: 300);
const defaultUpdateDuration = Duration(days: 1);
const MMDB = 'GEOIP.metadb';
const ASN = 'ASN.mmdb';
const GEOIP = 'GEOIP.dat';
const GEOSITE = 'GEOSITE.dat';
final double kHeaderHeight = system.isDesktop
    ? !system.isMacOS
          ? 40
          : 28
    : 0;
const profilesDirectoryName = 'profiles';
const localhost = '127.0.0.1';
const clashConfigKey = 'clash_config';
const configKey = 'config';
const double dialogCommonWidth = 300;
const repository = 'chen08209/FlClash';
const defaultExternalController = '127.0.0.1:9090';
const maxMobileWidth = 600;
const maxLaptopWidth = 840;
const defaultTestUrl = 'https://www.gstatic.com/generate_204';
final commonFilter = ImageFilter.blur(
  sigmaX: 5,
  sigmaY: 5,
  tileMode: TileMode.clamp,
);

const listEquality = ListEquality();
const navigationItemListEquality = ListEquality<NavigationItem>();
const trackerInfoListEquality = ListEquality<TrackerInfo>();
const stringListEquality = ListEquality<String>();
const intListEquality = ListEquality<int>();
const logListEquality = ListEquality<Log>();
const groupListEquality = ListEquality<Group>();
const ruleListEquality = ListEquality<Rule>();
const scriptListEquality = ListEquality<Script>();
const externalProviderListEquality = ListEquality<ExternalProvider>();
const packageListEquality = ListEquality<Package>();
const profileListEquality = ListEquality<Profile>();
const proxyGroupsEquality = ListEquality<ProxyGroup>();
const hotKeyActionListEquality = ListEquality<HotKeyAction>();
const stringAndStringMapEquality = MapEquality<String, String>();
const stringAndStringMapEntryListEquality =
    ListEquality<MapEntry<String, String>>();
const stringAndStringMapEntryIterableEquality =
    IterableEquality<MapEntry<String, String>>();
const stringAndObjectMapEntryIterableEquality =
    IterableEquality<MapEntry<String, Object?>>();
const delayMapEquality = MapEquality<String, Map<String, int?>>();
const stringSetEquality = SetEquality<String>();
const keyboardModifierListEquality = SetEquality<KeyboardModifier>();

const viewModeColumnsMap = {
  ViewMode.mobile: [2, 1],
  ViewMode.laptop: [3, 2],
  ViewMode.desktop: [4, 3],
};

const proxiesListStoreKey = PageStorageKey<String>('proxies_list');
const toolsStoreKey = PageStorageKey<String>('tools');
const profilesStoreKey = PageStorageKey<String>('profiles');

const defaultPrimaryColor = 0XFFD8C0C3;

double getWidgetHeight(num lines) {
  final space = 14.mAp;
  return max(lines * (80.ap + space) - space, 0);
}

const maxLength = 1000;

const mainIsolate = 'FlClashMainIsolate';

const serviceIsolate = 'FlClashServiceIsolate';

const defaultPrimaryColors = [
  0xFF795548,
  0xFF03A9F4,
  0xFFFFFF00,
  0XFFBBC9CC,
  0XFFABD397,
  defaultPrimaryColor,
  0XFF665390,
];

const scriptTemplate = '''
const main = (config) => {
  return config;
}''';

const backupDatabaseName = 'database.sqlite';
const configJsonName = 'config.json';
