import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class FlClashHttpOverrides extends HttpOverrides {
  static bool _isLoopbackHost(String rawHost) {
    final host = rawHost.trim().toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    return host == localhost || host == 'localhost' || host == '::1';
  }

  static String handleFindProxy(Uri url) {
    if (_isLoopbackHost(url.host)) {
      return 'DIRECT';
    }
    final ref = globalState.container;
    final isStart = ref.read(isStartProvider);
    final suspend = ref.read(suspendProvider);
    commonPrint.log('find ${url.scheme}://${url.host} proxy: $isStart');
    if (!isStart || suspend) return 'DIRECT';
    final mixedPort =
        ref.read(transientMixedPortOverrideProvider) ??
        ref.read(patchClashConfigProvider.select((state) => state.mixedPort));
    return 'PROXY localhost:$mixedPort';
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = handleFindProxy;
    return client;
  }
}
