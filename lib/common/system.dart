import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:ffi/ffi.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/macos_core_helper.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/widgets/input.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:flutter/foundation.dart';

typedef ProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);

class System {
  static System? _instance;
  final Future<AuthorizeCode> Function()? _authorizeOverride;
  final Future<bool> Function()? _checkIsAdminOverride;
  final ProcessRunner _runProcess;
  Future<AuthorizeCode>? _authorization;

  System._internal()
    : _authorizeOverride = null,
      _checkIsAdminOverride = null,
      _runProcess = Process.run;

  @visibleForTesting
  System.test(
    Future<AuthorizeCode> Function() authorize, {
    Future<bool> Function()? checkIsAdmin,
    ProcessRunner? runner,
  }) : _authorizeOverride = authorize,
       _checkIsAdminOverride = checkIsAdmin,
       _runProcess = runner ?? Process.run;

  factory System() {
    _instance ??= System._internal();
    return _instance!;
  }

  bool get isDesktop => isWindows || isMacOS || isLinux;

  bool get isWindows => Platform.isWindows;

  bool get isMacOS => Platform.isMacOS;

  bool get isAndroid => Platform.isAndroid;

  bool get isLinux => Platform.isLinux;

  Future<int> get version async {
    final deviceInfo = await DeviceInfoPlugin().deviceInfo;
    return switch (Platform.operatingSystem) {
      'macos' => (deviceInfo as MacOsDeviceInfo).majorVersion,
      'android' => (deviceInfo as AndroidDeviceInfo).version.sdkInt,
      'windows' => (deviceInfo as WindowsDeviceInfo).majorVersion,
      String() => 0,
    };
  }

  Future<bool> checkIsAdmin() async {
    if (_checkIsAdminOverride != null) {
      return _checkIsAdminOverride();
    }
    final corePath = appPath.corePath;
    if (system.isWindows) {
      final result = await windows?.checkService();
      return result == WindowsHelperServiceStatus.running;
    } else if (system.isMacOS) {
      return MacosCoreHelper(bundledPath: corePath).isReady();
    } else if (Platform.isLinux) {
      final result = await Process.run('stat', ['-c', '%U:%G %A', corePath]);
      final output = result.stdout.trim();
      if (output.startsWith('root:') && output.contains('rws')) {
        return true;
      }
      return false;
    }
    return true;
  }

  Future<String> getCoreExecutablePath({bool preferPrivileged = true}) async {
    final bundledPath = appPath.corePath;
    if (preferPrivileged &&
        isMacOS &&
        await MacosCoreHelper(bundledPath: bundledPath).isReady()) {
      return MacosCoreHelper.installedPath;
    }
    return bundledPath;
  }

  @visibleForTesting
  static List<String> aclArguments(String homeDirPath, String userName) {
    return [
      '-R',
      '+a',
      'user:$userName allow list,search,add_file,add_subdirectory,delete,delete_child,writeattr,file_inherit,directory_inherit',
      homeDirPath,
    ];
  }

  /// macOS 下特权核心（root）在数据目录写入 cache.db、规则集 provider 等文件时，
  /// 通过 APFS 继承 ACL 保证当前普通用户在切回日常代理或更新订阅时仍拥有完整读写删除权限。
  Future<void> grantHomeDirAccess(String homeDirPath) async {
    if (!isMacOS || homeDirPath.trim().isEmpty) return;
    final userName =
        (Platform.environment['USER'] ?? Platform.environment['LOGNAME'])
            ?.trim();
    if (userName == null || userName.isEmpty || userName == 'root') return;
    try {
      final dir = Directory(homeDirPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final result = await _runProcess(
        '/bin/chmod',
        aclArguments(homeDirPath, userName),
      );
      if (result.exitCode != 0) {
        commonPrint.log(
          'grantHomeDirAccess warning: exit=${result.exitCode}, stderr=${result.stderr}',
          logLevel: LogLevel.warning,
        );
      }
    } catch (e) {
      commonPrint.log(
        'grantHomeDirAccess failed: $e',
        logLevel: LogLevel.warning,
      );
    }
  }

  Future<AuthorizeCode> authorizeCore() {
    return _authorization ??= Future.sync(
      _authorizeOverride ?? _authorizeCore,
    ).whenComplete(() => _authorization = null);
  }

  Future<AuthorizeCode> _authorizeCore() async {
    if (system.isAndroid) {
      return AuthorizeCode.error;
    }
    final isAdmin = await checkIsAdmin();
    if (isAdmin) {
      return AuthorizeCode.none;
    }

    if (system.isWindows) {
      final result = await windows?.registerService();
      if (result == true) {
        return AuthorizeCode.success;
      }
      return AuthorizeCode.error;
    }

    if (system.isMacOS) {
      // Install the helper only from a persistent app location, not a temporary
      // Gatekeeper translocation whose source disappears after the app exits.
      if (appPath.corePath.contains('/AppTranslocation/')) {
        globalState.showNotifier(currentAppLocalizations.appTranslocationTip);
        return AuthorizeCode.error;
      }
      final helper = MacosCoreHelper(bundledPath: appPath.corePath);
      final arguments = [
        '-e',
        'do shell script ${jsonEncode(helper.installCommand)} with administrator privileges',
      ];
      final result = await Process.run('osascript', arguments);
      // The signed app bundle remains unchanged; verify the protected copy.
      if (await helper.isReady()) {
        return AuthorizeCode.success;
      }
      // 回读仍未提权：把 osascript 的输出记入日志，便于下次定位真正原因
      //（用户取消 / chown 解析失败 / 路径异常等），不再静默吞掉。
      commonPrint.log(
        'authorizeCore(macOS) 提权后回读校验未通过: '
        'exit=${result.exitCode}, stdout=${result.stdout}, stderr=${result.stderr}',
      );
      return AuthorizeCode.error;
    } else if (Platform.isLinux) {
      final password = await globalState.showCommonDialog<String>(
        child: InputDialog(
          obscureText: true,
          title: currentAppLocalizations.pleaseInputAdminPassword,
          value: '',
        ),
      );
      if (password == null || password.isEmpty) {
        return AuthorizeCode.error;
      }
      Future<bool> runSudoStdin(List<String> sudoArgs) async {
        final proc = await Process.start('sudo', ['-S', '-k', '-p', '', ...sudoArgs]);
        proc.stdin.writeln(password);
        await proc.stdin.flush();
        await proc.stdin.close();
        return await proc.exitCode == 0;
      }

      if (appPath.corePath.contains('/.mount_')) {
        globalState.showNotifier('AppImage 只读挂载包不支持原地提权，请使用 deb/rpm/tar 安装包');
        return AuthorizeCode.error;
      }
      final chownOk = await runSudoStdin(['chown', 'root:root', appPath.corePath]);
      final chmodOk = chownOk && await runSudoStdin(['chmod', '4755', appPath.corePath]);
      if (!chmodOk) {
        return AuthorizeCode.error;
      }
      return AuthorizeCode.success;
    }
    return AuthorizeCode.error;
  }

  Future<void> back() async {
    await app?.moveTaskToBack();
    await window?.hide();
  }

  Future<void> exit() async {
    if (system.isAndroid) {
      await SystemNavigator.pop();
    }
    await window?.close();
    window?.forceExit();
  }
}

final system = System();

final class _ServiceStatusStruct extends Struct {
  @Uint32()
  external int dwServiceType;
  @Uint32()
  external int dwCurrentState;
  @Uint32()
  external int dwControlsAccepted;
  @Uint32()
  external int dwWin32ExitCode;
  @Uint32()
  external int dwServiceSpecificExitCode;
  @Uint32()
  external int dwCheckPoint;
  @Uint32()
  external int dwWaitHint;
}

class Windows {
  static Windows? _instance;
  late DynamicLibrary _shell32;
  late DynamicLibrary _advapi32;

  Windows._internal() {
    _shell32 = DynamicLibrary.open('shell32.dll');
    _advapi32 = DynamicLibrary.open('advapi32.dll');
  }

  factory Windows() {
    _instance ??= Windows._internal();
    return _instance!;
  }

  bool runas(String command, String arguments, {int showCmd = 0}) {
    final commandPtr = command.toNativeUtf16();
    final argumentsPtr = arguments.toNativeUtf16();
    final operationPtr = 'runas'.toNativeUtf16();

    final shellExecute = _shell32
        .lookupFunction<
          Int32 Function(
            Pointer<Utf16> hwnd,
            Pointer<Utf16> lpOperation,
            Pointer<Utf16> lpFile,
            Pointer<Utf16> lpParameters,
            Pointer<Utf16> lpDirectory,
            Int32 nShowCmd,
          ),
          int Function(
            Pointer<Utf16> hwnd,
            Pointer<Utf16> lpOperation,
            Pointer<Utf16> lpFile,
            Pointer<Utf16> lpParameters,
            Pointer<Utf16> lpDirectory,
            int nShowCmd,
          )
        >('ShellExecuteW');

    final result = shellExecute(
      nullptr,
      operationPtr,
      commandPtr,
      argumentsPtr,
      nullptr,
      showCmd,
    );

    calloc.free(commandPtr);
    calloc.free(argumentsPtr);
    calloc.free(operationPtr);

    commonPrint.log(
      'windows runas: $command $arguments resultCode:$result',
      logLevel: LogLevel.warning,
    );

    if (result <= 32) {
      return false;
    }
    return true;
  }

  // Future<void> _killProcess(int port) async {
  //   final result = await Process.run('netstat', ['-ano']);
  //   final lines = result.stdout.toString().trim().split('\n');
  //   for (final line in lines) {
  //     if (!line.contains(':$port') || !line.contains('LISTENING')) {
  //       continue;
  //     }
  //     final parts = line.trim().split(RegExp(r'\s+'));
  //     final pid = int.tryParse(parts.last);
  //     if (pid != null) {
  //      await Process.run('taskkill', ['/PID', pid.toString(), '/F']);
  //     }
  //   }
  // }

  int? queryServiceCurrentState(String serviceName) {
    const scManagerConnect = 0x0001;
    const serviceQueryStatus = 0x0004;

    final openScManager = _advapi32
        .lookupFunction<
          IntPtr Function(
            Pointer<Utf16> lpMachineName,
            Pointer<Utf16> lpDatabaseName,
            Uint32 dwDesiredAccess,
          ),
          int Function(
            Pointer<Utf16> lpMachineName,
            Pointer<Utf16> lpDatabaseName,
            int dwDesiredAccess,
          )
        >('OpenSCManagerW');
    final openService = _advapi32
        .lookupFunction<
          IntPtr Function(
            IntPtr hSCManager,
            Pointer<Utf16> lpServiceName,
            Uint32 dwDesiredAccess,
          ),
          int Function(
            int hSCManager,
            Pointer<Utf16> lpServiceName,
            int dwDesiredAccess,
          )
        >('OpenServiceW');
    final queryServiceStatus = _advapi32
        .lookupFunction<
          Int32 Function(
            IntPtr hService,
            Pointer<_ServiceStatusStruct> lpServiceStatus,
          ),
          int Function(
            int hService,
            Pointer<_ServiceStatusStruct> lpServiceStatus,
          )
        >('QueryServiceStatus');
    final closeServiceHandle = _advapi32
        .lookupFunction<
          Int32 Function(IntPtr hSCObject),
          int Function(int hSCObject)
        >('CloseServiceHandle');

    final scm = openScManager(nullptr, nullptr, scManagerConnect);
    if (scm == 0) return null;
    final namePtr = serviceName.toNativeUtf16();
    final statusPtr = calloc<_ServiceStatusStruct>();
    try {
      final svc = openService(scm, namePtr, serviceQueryStatus);
      if (svc == 0) return null;
      try {
        final ok = queryServiceStatus(svc, statusPtr);
        if (ok == 0) return null;
        return statusPtr.ref.dwCurrentState;
      } finally {
        closeServiceHandle(svc);
      }
    } finally {
      calloc.free(statusPtr);
      calloc.free(namePtr);
      closeServiceHandle(scm);
    }
  }

  Future<WindowsHelperServiceStatus> checkService() async {
    const serviceRunning = 4;
    final stateCode = queryServiceCurrentState(appHelperService);
    if (stateCode == null) {
      return WindowsHelperServiceStatus.none;
    }
    if (stateCode == serviceRunning && await request.pingHelper()) {
      return WindowsHelperServiceStatus.running;
    }
    return WindowsHelperServiceStatus.presence;
  }

  @visibleForTesting
  static String encodePowerShellUtf16LeBase64(String script) {
    final units = script.codeUnits;
    final bytes = Uint8List(units.length * 2);
    for (var i = 0; i < units.length; i++) {
      final u = units[i];
      bytes[i * 2] = u & 0xff;
      bytes[i * 2 + 1] = (u >> 8) & 0xff;
    }
    return base64Encode(bytes);
  }

  @visibleForTesting
  static String buildWindowsServiceRegistrationPowerShell({
    required String serviceName,
    required String helperExePath,
    required String coreExePath,
    required bool serviceAlreadyPresent,
  }) {
    String psQuote(String raw) => "'${raw.replaceAll("'", "''")}'";
    final exeDir = dirname(helperExePath);
    final wintunPath = join(exeDir, 'wintun.dll');
    return '''
\$ErrorActionPreference = 'Stop'
\$svc = ${psQuote(serviceName)}
\$helper = ${psQuote(helperExePath)}
\$core = ${psQuote(coreExePath)}
\$wintun = ${psQuote(wintunPath)}
\$pf = [Environment]::GetFolderPath('ProgramFiles')
\$pf86 = [Environment]::GetFolderPath('ProgramFilesX86')
\$inProgramFiles = (\$pf -and \$helper.StartsWith(\$pf, [StringComparison]::OrdinalIgnoreCase)) -or (\$pf86 -and \$helper.StartsWith(\$pf86, [StringComparison]::OrdinalIgnoreCase))
if (-not \$inProgramFiles) {
  foreach (\$bin in @(\$helper, \$core, \$wintun)) {
    if (Test-Path -LiteralPath \$bin) {
      & icacls.exe \$bin /inheritance:r /grant:r '*S-1-5-18:(F)' '*S-1-5-32-544:(F)' '*S-1-5-11:(RX)' | Out-Null
    }
  }
}
\$startMode = if (\$inProgramFiles) { 'auto' } else { 'demand' }
\$binArg = 'binPath= "' + \$helper.Replace('"', '') + '"'
\$startArg = 'start= ' + \$startMode
if (Test-Path -LiteralPath \$core) {
  & netsh.exe advfirewall firewall delete rule name='Mclash Core' 2>\$null | Out-Null
  & netsh.exe advfirewall firewall add rule name='Mclash Core' dir=in action=allow program=\$core enable=yes profile=any | Out-Null
  & netsh.exe advfirewall firewall add rule name='Mclash Core' dir=out action=allow program=\$core enable=yes profile=any | Out-Null
}
& sc.exe stop FlClashHelperService 2>\$null | Out-Null
& taskkill.exe /F /IM 'FlClashHelperService.exe' 2>\$null | Out-Null
& sc.exe delete FlClashHelperService 2>\$null | Out-Null
if (${serviceAlreadyPresent ? r'$true' : r'$false'}) {
  & sc.exe stop \$svc | Out-Null
  & taskkill.exe /F /IM (\$svc + '.exe') 2>\$null | Out-Null
  Start-Sleep -Milliseconds 300
  & sc.exe config \$svc \$binArg \$startArg | Out-Null
} else {
  & sc.exe create \$svc \$binArg \$startArg | Out-Null
}
& sc.exe failure \$svc reset= 86400 actions= restart/1500/restart/2000/restart/5000 | Out-Null
& sc.exe failureflag \$svc 1 | Out-Null
& sc.exe sdset \$svc 'D:(A;;CCLCSWRPWPDTLOCRRC;;;SY)(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)(A;;CCLCSWRPLOCRRC;;;IU)(A;;CCLCSWLOCRRC;;;SU)' 2>\$null | Out-Null
Start-Service -Name \$svc
''';
  }

  /// Attempt to wake an already-registered `MclashHelperService` without UAC:
  /// covers SCM `FailureActions` auto-restart in progress as well as manual
  /// `Stop-Service` recovery (permitted by the `RP` interactive-user SDDL ACE).
  Future<bool> tryWakeInstalledService({
    Duration maxWait = const Duration(milliseconds: 3600),
  }) async {
    final initial = await checkService();
    if (initial == WindowsHelperServiceStatus.running) {
      return true;
    }
    if (initial == WindowsHelperServiceStatus.none) {
      return false;
    }
    try {
      await Process.run('sc.exe', ['start', appHelperService]);
    } catch (_) {}
    final deadline = DateTime.now().add(maxWait);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (await checkService() == WindowsHelperServiceStatus.running) {
        return true;
      }
    }
    return await checkService() == WindowsHelperServiceStatus.running;
  }

  Future<bool> registerService() async {
    final status = await checkService();

    if (status == WindowsHelperServiceStatus.running) {
      return true;
    }
    if (status == WindowsHelperServiceStatus.presence) {
      if (await tryWakeInstalledService()) {
        return true;
      }
    }

    final script = buildWindowsServiceRegistrationPowerShell(
      serviceName: appHelperService,
      helperExePath: appPath.helperPath,
      coreExePath: appPath.corePath,
      serviceAlreadyPresent: status == WindowsHelperServiceStatus.presence,
    );
    final encoded = encodePowerShellUtf16LeBase64(script);
    final psArgs =
        '-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand $encoded';

    final res = runas('powershell.exe', psArgs);
    if (!res) {
      return false;
    }

    await Future.delayed(const Duration(milliseconds: 300));
    final retryStatus = await retry(
      task: checkService,
      maxAttempts: 5,
      retryIf: (status) => status != WindowsHelperServiceStatus.running,
      delay: const Duration(seconds: 1),
    );
    return retryStatus == WindowsHelperServiceStatus.running;
  }

  Future<bool> registerTask(String appName) async {
    final escapedExe = const HtmlEscape(HtmlEscapeMode.element).convert(
      Platform.resolvedExecutable.replaceAll('"', ''),
    );
    final taskXml =
        '''
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <Principals>
    <Principal id="Author">
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Triggers>
    <LogonTrigger/>
  </Triggers>
  <Settings>
    <MultipleInstancesPolicy>Parallel</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>false</AllowHardTerminate>
    <StartWhenAvailable>false</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT72H</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>"$escapedExe"</Command>
    </Exec>
  </Actions>
</Task>''';
    final tempDir = await Directory.systemTemp.createTemp('mclash_task_');
    try {
      final taskPath = join(tempDir.path, 'task.xml');
      await File(
        taskPath,
      ).writeAsBytes(taskXml.encodeUtf16LeWithBom, flush: true);
      final safeTaskName = appName.replaceAll('"', '');
      final commandLine = '/Create /TN "$safeTaskName" /XML "$taskPath" /F';
      final ok = runas('schtasks.exe', commandLine);
      if (ok) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
      }
      return ok;
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  }
}

final windows = system.isWindows ? Windows() : null;

class MacOS {
  static MacOS? _instance;

  List<String>? originDns;

  MacOS._internal();

  factory MacOS() {
    _instance ??= MacOS._internal();
    return _instance!;
  }

  @visibleForTesting
  static String? parseServiceNameFromOrder(String output, String device) {
    final trimmedDevice = device.trim();
    if (trimmedDevice.isEmpty) return null;
    final deviceToken = 'Device: $trimmedDevice)';
    for (final block in output.split(RegExp(r'\n\s*\n'))) {
      if (!block.contains(deviceToken)) continue;
      for (final rawLine in block.split('\n')) {
        final match = RegExp(r'^\(\d+\)\s+(.+)$').firstMatch(rawLine.trim());
        if (match != null) {
          final name = match.group(1)?.trim();
          if (name != null && name.isNotEmpty) {
            return name;
          }
        }
      }
    }
    return null;
  }

  Future<String?> get defaultServiceName async {
    final result = await Process.run('route', ['-n', 'get', 'default']);
    final output = result.stdout.toString();
    final match = RegExp(
      r'^\s*interface:\s*(\S+)\s*$',
      multiLine: true,
    ).firstMatch(output);
    final device = match?.group(1);
    if (device == null || device.isEmpty) {
      return null;
    }
    final serviceResult = await Process.run('networksetup', [
      '-listnetworkserviceorder',
    ]);
    return parseServiceNameFromOrder(
      serviceResult.stdout.toString(),
      device,
    );
  }

  Future<List<String>?> get systemDns async {
    final deviceServiceName = await defaultServiceName;
    if (deviceServiceName == null) {
      return null;
    }
    final result = await Process.run('networksetup', [
      '-getdnsservers',
      deviceServiceName,
    ]);
    final output = result.stdout.toString().trim();
    if (output.startsWith("There aren't any DNS Servers set on")) {
      originDns = [];
    } else {
      originDns = output.split('\n');
    }
    return originDns;
  }

  Future<void> updateDns(bool restore) async {
    if (restore && originDns == null) {
      return;
    }
    final serviceName = await defaultServiceName;
    if (serviceName == null) {
      return;
    }
    List<String>? nextDns;
    if (restore) {
      nextDns = originDns;
    } else {
      final originDns = await systemDns;
      if (originDns == null) {
        return;
      }
      const needAddDns = '223.5.5.5';
      if (originDns.contains(needAddDns)) {
        return;
      }
      nextDns = List.from(originDns)..add(needAddDns);
    }
    if (nextDns == null) {
      return;
    }
    await Process.run('networksetup', [
      '-setdnsservers',
      serviceName,
      if (nextDns.isNotEmpty) ...nextDns,
      if (nextDns.isEmpty) 'Empty',
    ]);
  }
}

final macOS = system.isMacOS ? MacOS() : null;
