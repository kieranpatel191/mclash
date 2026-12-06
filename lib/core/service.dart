import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/macos_core_helper.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/core.dart';

import 'interface.dart';
import 'transport.dart';

typedef CoreProcessStarter =
    Future<Process> Function(String executable, List<String> arguments);

class CoreService extends CoreHandlerInterface {
  static CoreService? _instance;

  late final IPCCoreTransport _transport;
  late final CoreProcessStarter _startProcess;
  late final Future<String> Function({bool preferPrivileged}) _resolveExecutable;
  late final String Function() _resolveBundledPath;
  late final Future<void> Function()? _ensureTransportReady;

  Future<bool>? _pendingShutdown;
  Future<void>? _pendingStart;
  bool _suppressDisconnectCrash = false;
  bool _listenerResetDuringShutdown = false;

  final Map<String, Completer> _callbackCompleterMap = {};

  Process? _process;
  String? _activeExecutablePath;
  bool _startedViaWindowsHelper = false;
  bool _skipPrivilegedHelper = false;
  String? _lastPrivilegedStartError;
  final bool _verifyPrivilegedHandshake;

  static Future<Process> _sanitizedStartProcess(
    String executable,
    List<String> arguments,
  ) {
    const allowedKeys = <String>{
      'PATH',
      'HOME',
      'TMPDIR',
      'USER',
      'LOGNAME',
      'LANG',
      'LC_ALL',
      'SystemRoot',
      'SYSTEMROOT',
      'WINDIR',
      'USERPROFILE',
      'APPDATA',
      'LOCALAPPDATA',
      'PROGRAMDATA',
      'TEMP',
      'TMP',
      'PATHEXT',
      'COMSPEC',
    };
    final cleanEnv = <String, String>{};
    Platform.environment.forEach((key, value) {
      if (allowedKeys.contains(key)) {
        cleanEnv[key] = value;
      }
    });
    return Process.start(
      executable,
      arguments,
      environment: cleanEnv,
      includeParentEnvironment: false,
    );
  }

  factory CoreService() {
    _instance ??= CoreService._internal();
    return _instance!;
  }

  CoreService._internal()
    : _startProcess = _sanitizedStartProcess,
      _resolveExecutable = system.getCoreExecutablePath,
      _resolveBundledPath = (() => appPath.corePath),
      _verifyPrivilegedHandshake = true {
    _transport = IPCCoreTransport(
      address: system.isWindows ? windowsPipeName : unixSocketPath,
    );
    _ensureTransportReady = () => _transport.ensureListenerReady();
    _initServer();
  }

  @visibleForTesting
  CoreService.test(
    IPCCoreTransport transport,
    Process? process, {
    CoreProcessStarter? processStarter,
    Future<String> Function({bool preferPrivileged})? resolveExecutable,
    String Function()? resolveBundledPath,
    Future<void> Function()? ensureTransportReady,
    bool verifyPrivilegedHandshake = false,
  }) : _startProcess = processStarter ?? Process.start,
       _resolveExecutable =
           resolveExecutable ?? system.getCoreExecutablePath,
       _resolveBundledPath = resolveBundledPath ?? (() => appPath.corePath),
       _ensureTransportReady = ensureTransportReady,
       _verifyPrivilegedHandshake = verifyPrivilegedHandshake {
    _transport = transport;
    _process = process;
  }

  @override
  bool get isPrivilegedHelperActive =>
      (_process != null &&
          _activeExecutablePath == MacosCoreHelper.installedPath) ||
      _startedViaWindowsHelper;

  @override
  bool get needsPrivilegedRestartForTun =>
      (system.isMacOS || system.isWindows) && !isPrivilegedHelperActive;

  @override
  String? get activeCoreExecutablePath => _activeExecutablePath;

  @override
  String? get lastPrivilegedStartError => _lastPrivilegedStartError;

  @override
  void preparePrivilegedAttempt() {
    _skipPrivilegedHelper = false;
  }

  Future<void> handleResult(ActionResult result) async {
    final id = result.id;
    final completer = id != null ? _callbackCompleterMap.remove(id) : null;
    final data = await parasResult(result);
    if (id?.isEmpty == true) {
      coreEventManager.sendEvent(CoreEvent.fromJson(result.data));
    }
    if (completer?.isCompleted == true) {
      return;
    }
    completer?.complete(data);
  }

  Future<void> _initServer() async {
    await _transport.init();

    _transport.onDisconnect = () {
      if (_suppressDisconnectCrash) return;
      _handleInvokeCrashEvent();
    };

    _transport.dataStream
        .transform(uint8ListToListIntConverter)
        .transform(utf8.decoder)
        .listen(
          (data) async {
            try {
              final dataJson = await data.trim().commonToJSON<dynamic>();
              handleResult(ActionResult.fromJson(dataJson));
            } catch (e) {
              commonPrint.log(
                'Failed to parse transport data: $e',
                logLevel: LogLevel.error,
              );
            }
          },
          onError: (error) {
            commonPrint.log(
              'Transport data stream error: $error',
              logLevel: LogLevel.error,
            );
          },
        );
  }

  void _handleInvokeCrashEvent() {
    coreEventManager.sendEvent(
      const CoreEvent(type: CoreEventType.crash, data: 'core done'),
    );
  }

  Future<void> start() {
    return _pendingStart ??= _startInternal().whenComplete(
      () => _pendingStart = null,
    );
  }

  Future<void> _startInternal() async {
    _suppressDisconnectCrash = true;
    try {
      if (_pendingShutdown != null && !await _pendingShutdown!) {
        throw StateError('Previous core could not be stopped');
      }
      if (_process != null) {
        if (!await shutdown(false)) {
          throw StateError('Previous core is still running');
        }
      }
      if (system.isWindows &&
          !_skipPrivilegedHelper &&
          await system.checkIsAdmin()) {
        try {
          final isSuccess = await request.startCoreByHelper(_transport.address);
          if (isSuccess) {
            await _transport.connectionCompleter.future.timeout(
              const Duration(seconds: 15),
            );
            _startedViaWindowsHelper = true;
            _activeExecutablePath =
                '${appPath.corePath} (via $appHelperService)';
            _lastPrivilegedStartError = null;
            return;
          }
          _lastPrivilegedStartError =
              '$appHelperService returned non-empty error on /start';
          _skipPrivilegedHelper = true;
          commonPrint.log(
            '[PRIV-FALLBACK] Windows 特权服务启动内核返回错误 ($appHelperService)，自动切换普通进程模式保活日常连接',
            logLevel: LogLevel.error,
          );
          await request.stopCoreByHelper();
          await _transport.resetListener();
        } catch (e) {
          _lastPrivilegedStartError = e.toString();
          _skipPrivilegedHelper = true;
          commonPrint.log(
            '[PRIV-FALLBACK] Windows 特权服务启动内核失败 ($appHelperService)，自动切换普通进程模式保活日常连接: $e',
            logLevel: LogLevel.error,
          );
          await request.stopCoreByHelper();
          await _transport.resetListener();
        }
      }
      final bundledPath = _resolveBundledPath();
      final preferredExecutable = await _resolveExecutable(
        preferPrivileged: !_skipPrivilegedHelper,
      );
      await _ensureTransportReady?.call();
      try {
        await _spawnAndAwaitIpc(preferredExecutable);
        if (preferredExecutable == MacosCoreHelper.installedPath) {
          _lastPrivilegedStartError = null;
        }
      } catch (e) {
        var effectiveError = e;
        final triedPrivileged =
            system.isMacOS &&
            preferredExecutable == MacosCoreHelper.installedPath &&
            preferredExecutable != bundledPath;
        if (triedPrivileged) {
          final errText = e.toString();
          final isHardAuthRejection =
              errText.contains(': 78') || errText.contains('[PRIV-AUTH]');
          // If the privileged helper failed due to a transient IPC/socket hiccup
          // (not an explicit exit(78) code-signing rejection), rebuild the IPC
          // listener first and retry the privileged helper once before downgrading!
          var listenerAlreadyReset = false;
          if (!isHardAuthRejection) {
            commonPrint.log(
              '[PRIV-RETRY] 特权内核首次握手未就绪 ($e)，正在重建 IPC 通道并重试特权启动…',
              logLevel: LogLevel.warning,
            );
            await shutdown(false);
            try {
              if (!_listenerResetDuringShutdown) {
                await _transport.resetListener();
              }
              await _ensureTransportReady?.call();
              listenerAlreadyReset = true;
              await _spawnAndAwaitIpc(preferredExecutable);
              _lastPrivilegedStartError = null;
              return;
            } catch (retryErr) {
              effectiveError = retryErr;
              listenerAlreadyReset = false;
            }
          }
          _lastPrivilegedStartError = effectiveError.toString();
          _skipPrivilegedHelper = true;
          commonPrint.log(
            '[PRIV-FALLBACK] 特权内核启动失败 ($preferredExecutable)，自动切换包内标准内核保活日常连接: $effectiveError',
            logLevel: LogLevel.error,
          );
          await shutdown(false);
          try {
            if (!listenerAlreadyReset && !_listenerResetDuringShutdown) {
              await _transport.resetListener();
            }
            await _spawnAndAwaitIpc(bundledPath);
            return;
          } catch (fallbackErr) {
            commonPrint.log(
              'Fallback bundled core also failed to start: $fallbackErr',
              logLevel: LogLevel.error,
            );
            await shutdown(false);
            _handleInvokeCrashEvent();
            rethrow;
          }
        }
        commonPrint.log(
          'Failed to start core process ($preferredExecutable): $effectiveError',
          logLevel: LogLevel.error,
        );
        await shutdown(false);
        _handleInvokeCrashEvent();
        rethrow;
      }
    } finally {
      _suppressDisconnectCrash = false;
    }
  }

  Future<void> _spawnAndAwaitIpc(String executable) async {
    commonPrint.log('Starting core process: $executable');
    final recentDiagLines = <String>[];
    void appendDiagLine(String raw, {required bool isStderr}) {
      for (final line in raw.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final isCriticalStdout =
            trimmed.contains('[PRIV-AUTH]') ||
            trimmed.contains('[CORE-ERR]') ||
            trimmed.contains('panic:') ||
            trimmed.contains('fatal error:');
        if (isStderr || isCriticalStdout) {
          if (recentDiagLines.length >= 8) {
            recentDiagLines.removeAt(0);
          }
          recentDiagLines.add(trimmed);
          commonPrint.log(
            '[CORE-PROC] $trimmed',
            logLevel: trimmed.contains('[CORE-ERR]') ||
                    trimmed.contains('[PRIV-AUTH]') ||
                    trimmed.contains('panic:')
                ? LogLevel.error
                : LogLevel.warning,
          );
        }
      }
    }

    _process = await _startProcess(executable, [_transport.address]);
    _activeExecutablePath = executable;
    final process = _process!;
    process.stdout.transform(utf8.decoder).listen((chunk) {
      appendDiagLine(chunk, isStderr: false);
    }, onError: (_) {});
    process.stderr.transform(utf8.decoder).listen((chunk) {
      appendDiagLine(chunk, isStderr: true);
    }, onError: (_) {});

    await Future.any<void>([
      _transport.connectionCompleter.future,
      process.exitCode.then<void>((code) async {
        // Yield briefly so buffered stderr/stdout listeners flush before throwing.
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final detail = recentDiagLines.isEmpty
            ? ''
            : ' | ${recentDiagLines.join(" ; ")}';
        throw StateError('Core exited before IPC connection: $code$detail');
      }),
    ]).timeout(const Duration(seconds: 15));

    // On macOS privileged helper startup, socket accept() (TYPE_CONNECTED) fires
    // BEFORE Go's authorizePeer(conn) finishes. Verify post-auth frame readiness
    // before declaring startup successful so exit(78) reliably triggers fallback.
    if (_verifyPrivilegedHandshake &&
        system.isMacOS &&
        executable == MacosCoreHelper.installedPath) {
      final probeId = 'handshake#${utils.id}';
      final probeCompleter = Completer<dynamic>();
      _callbackCompleterMap[probeId] = probeCompleter;
      try {
        await sendMessage(
          json.encode(
            Action(id: probeId, method: ActionMethod.getIsInit, data: null),
          ),
        );
        await Future.any<void>([
          probeCompleter.future.then<void>((_) {}),
          process.exitCode.then<void>((code) async {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            final detail = recentDiagLines.isEmpty
                ? ''
                : ' | ${recentDiagLines.join(" ; ")}';
            throw StateError(
              'Core exited during privileged handshake: $code$detail',
            );
          }),
        ]).timeout(const Duration(seconds: 6));
      } finally {
        _callbackCompleterMap.remove(probeId);
      }
    }
    commonPrint.log('Core IPC connected ($executable)');
  }

  @override
  FutureOr<bool> destroy() async {
    await shutdown(false);
    await _transport.close();
    return true;
  }

  Future<void> sendMessage(String message) async {
    await _transport.connectionCompleter.future;
    await _transport.send(message);
  }

  @override
  Future<bool> shutdown(bool isUser) {
    return _pendingShutdown ??= _shutdown().whenComplete(
      () => _pendingShutdown = null,
    );
  }

  Future<bool> _shutdown() async {
    final prevSuppress = _suppressDisconnectCrash;
    _suppressDisconnectCrash = true;
    _listenerResetDuringShutdown = false;
    try {
      final process = _process;
      final activeExec = _activeExecutablePath;
      final wasWindowsHelper = _startedViaWindowsHelper;
      _process = null;
      _activeExecutablePath = null;
      _startedViaWindowsHelper = false;
      if (system.isWindows) {
        if (wasWindowsHelper) {
          try {
            await _transport
                .send(
                  json.encode(
                    Action(
                      id: 'shutdown#${utils.id}',
                      method: ActionMethod.shutdown,
                      data: null,
                    ),
                  ),
                )
                .timeout(const Duration(milliseconds: 300));
            await Future<void>.delayed(const Duration(milliseconds: 120));
          } catch (_) {}
        }
        await request.stopCoreByHelper();
      }
      if (process == null) {
        _transport.disconnected();
        _clearCompleter();
        return true;
      }
      final signaled = process.kill(ProcessSignal.sigterm);
      if (!signaled && activeExec == MacosCoreHelper.installedPath) {
        // On macOS setuid-root helper (euid=0), cross-UID kill(2) returns EPERM (false).
        // Verify the helper has not already exited (e.g. exit 78 during startup fallback)
        // before sending graceful IPC shutdown + tearing down the listener fd.
        var alreadyExited = false;
        await Future.any<void>([
          process.exitCode.then<void>((_) => alreadyExited = true),
          Future<void>.delayed(Duration.zero),
        ]);
        if (!alreadyExited) {
          try {
            await _transport
                .send(
                  json.encode(
                    Action(
                      id: 'shutdown#${utils.id}',
                      method: ActionMethod.shutdown,
                      data: null,
                    ),
                  ),
                )
                .timeout(const Duration(milliseconds: 250));
          } catch (_) {}
          _transport.disconnected();
          _clearCompleter();
          try {
            await _transport.resetListener();
            _listenerResetDuringShutdown = true;
          } catch (_) {}
        } else {
          _transport.disconnected();
          _clearCompleter();
          try {
            await _transport.resetListener();
            _listenerResetDuringShutdown = true;
          } catch (_) {}
        }
      } else {
        _transport.disconnected();
        _clearCompleter();
      }
      try {
        await process.exitCode.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
        try {
          await process.exitCode.timeout(const Duration(seconds: 2));
        } on TimeoutException {
          _process = process;
          return false;
        }
      }
      return true;
    } finally {
      _suppressDisconnectCrash = prevSuppress;
    }
  }

  void _clearCompleter() {
    for (final completer in _callbackCompleterMap.values) {
      completer.safeCompleter(null);
    }
    _callbackCompleterMap.clear();
  }

  @override
  Future<String> preload() async {
    try {
      await start();
      return '';
    } catch (error) {
      return 'Core startup failed: $error';
    }
  }

  @override
  Future<T?> invoke<T>({
    required ActionMethod method,
    dynamic data,
    Duration? timeout,
  }) async {
    final id = '${method.name}#${utils.id}';
    final completer = Completer<T?>();
    _callbackCompleterMap[id] = completer;
    unawaited(
      sendMessage(
        json.encode(Action(id: id, method: method, data: data)),
      ).catchError((Object e) {
        commonPrint.log(
          'IPC send failed ($id): $e',
          logLevel: LogLevel.warning,
        );
        final pending = _callbackCompleterMap.remove(id);
        pending?.safeCompleter(null);
      }),
    );
    return completer.future.withTimeout(
      timeout: timeout,
      onLast: () {
        final pending = _callbackCompleterMap.remove(id);
        pending?.safeCompleter(null);
      },
      tag: id,
      onTimeout: () => null,
    );
  }

  @override
  Completer get completer => _transport.connectionCompleter;
}

final coreService = system.isDesktop ? CoreService() : null;
