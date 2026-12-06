import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/config.dart';
import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

final ValueNotifier<bool> ambientMotionActiveNotifier = ValueNotifier<bool>(
  true,
);

class Window {
  static Window? _instance;
  bool _currentlyVisible = true;
  bool _currentlyFocused = true;

  bool get isCurrentlyVisible => _currentlyVisible;
  bool get isCurrentlyFocused => _currentlyFocused;

  void _syncAmbientMotion() {
    final next = _currentlyVisible && _currentlyFocused;
    if (ambientMotionActiveNotifier.value != next) {
      ambientMotionActiveNotifier.value = next;
    }
  }

  void onFocused() {
    _currentlyVisible = true;
    _currentlyFocused = true;
    _syncAmbientMotion();
    render?.resume();
  }

  void onBlurred() {
    _currentlyFocused = false;
    _syncAmbientMotion();
  }

  void onMinimized() {
    _currentlyVisible = false;
    _currentlyFocused = false;
    _syncAmbientMotion();
    render?.pauseImmediate();
  }

  void onRestored() {
    _currentlyVisible = true;
    _currentlyFocused = true;
    _syncAmbientMotion();
    render?.resume();
  }

  Window._internal();

  factory Window() {
    _instance ??= Window._internal();
    return _instance!;
  }

  Future<void> init(int version, WindowProps props) async {
    final acquire = await singleInstanceLock.acquire();
    if (!acquire) {
      exit(0);
    }
    if (system.isWindows) {
      protocol.register('mclash');
      protocol.registerIfUnclaimed('clash');
      protocol.registerIfUnclaimed('clashmeta');
    }
    await windowManager.ensureInitialized();
    // kDebugMode ? Size(680, 580) :
    final WindowOptions windowOptions = WindowOptions(
      size: props.size,
      minimumSize: const Size(380, 400),
    );
    if (!system.isMacOS || version > 10) {
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    }
    await windowManager.setMaximizable(true);
    await _windowPosition(props);
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.setPreventClose(true);
    });
  }

  Future<void> _windowPosition(WindowProps props) async {
    if (!system.isMacOS) {
      final left = props.left;
      final top = props.top;
      final size = props.size;
      if (left == null || top == null || (left == 0 && top == 0)) {
        await windowManager.setAlignment(Alignment.center);
      } else {
        final right = left + size.width;
        final displays = await screenRetriever.getAllDisplays();
        final isPositionValid = displays.any((display) {
          final pos = display.visiblePosition ?? Offset.zero;
          final sz = display.visibleSize ?? display.size;
          final displayBounds = Rect.fromLTWH(
            pos.dx,
            pos.dy,
            sz.width,
            sz.height,
          );
          final horizontalOverlap =
              (right < displayBounds.right ? right : displayBounds.right) -
              (left > displayBounds.left ? left : displayBounds.left);
          // Require the custom 40px frameless WindowHeader drag bar to remain reachable.
          return top >= displayBounds.top &&
              top + 40 <= displayBounds.bottom &&
              horizontalOverlap >= 80;
        });
        if (isPositionValid) {
          await windowManager.setPosition(Offset(left, top));
        } else {
          await windowManager.setAlignment(Alignment.center);
        }
      }
    }
  }

  Future<void> show() async {
    _currentlyVisible = true;
    _currentlyFocused = true;
    _syncAmbientMotion();
    render?.resume();
    await windowManager.show();
    await windowManager.focus();
    await windowManager.setSkipTaskbar(false);
  }

  Future<bool> get isVisible async {
    final value = await windowManager.isVisible();
    commonPrint.log('window visible check: $value');
    return value;
  }

  Future<void> close() async {
    await windowManager.close();
  }

  void forceExit() {
    exit(0);
  }

  Future<void> hide() async {
    _currentlyVisible = false;
    _currentlyFocused = false;
    _syncAmbientMotion();
    render?.pauseImmediate();
    await windowManager.hide();
    await windowManager.setSkipTaskbar(true);
  }
}

final window = system.isDesktop ? Window() : null;
