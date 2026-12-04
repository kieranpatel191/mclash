import 'dart:async';
import 'dart:io';

import 'package:fl_clash/custom/ai_shield/ai_shield_conflict.dart';
import 'package:flutter/foundation.dart';

typedef RadarProcessRunner =
    Future<ProcessResult> Function(String executable, List<String> arguments);
typedef RadarPortProbe = Future<bool> Function(int port);
typedef RadarFileReader = Future<String?> Function(String path);

class DetectedProxyClient {
  final String id;
  final String name;
  final String categoryLabel;
  final String processHint;

  const DetectedProxyClient({
    required this.id,
    required this.name,
    required this.categoryLabel,
    required this.processHint,
  });
}

class HostProxyPortStatus {
  final int port;
  final bool isListening;
  final bool isMclashMainTarget;
  final bool isMclashAiTarget;
  final bool ownedByMclash;
  final bool hasConflictWithMclash;
  final String ownerLabel;
  final String roleHint;

  const HostProxyPortStatus({
    required this.port,
    required this.isListening,
    this.isMclashMainTarget = false,
    this.isMclashAiTarget = false,
    this.ownedByMclash = false,
    this.hasConflictWithMclash = false,
    required this.ownerLabel,
    required this.roleHint,
  });
}

class HostSystemProxyInspection {
  final bool anyEnabled;
  final String? httpEndpoint;
  final String? httpsEndpoint;
  final String? socksEndpoint;
  final String? pacUrl;
  final int? primaryLocalPort;
  final bool pointsToDeadLocalPort;
  final bool hijackedFromMclash;
  final String summaryLabel;
  final String detailExplanation;

  const HostSystemProxyInspection({
    required this.anyEnabled,
    this.httpEndpoint,
    this.httpsEndpoint,
    this.socksEndpoint,
    this.pacUrl,
    this.primaryLocalPort,
    this.pointsToDeadLocalPort = false,
    this.hijackedFromMclash = false,
    required this.summaryLabel,
    required this.detailExplanation,
  });

  static const cleanDisabled = HostSystemProxyInspection(
    anyEnabled: false,
    summaryLabel: '系统代理未开启',
    detailExplanation: '当前系统全局 HTTP/SOCKS 代理处于关闭状态，无残留死端口。',
  );
}

class HostShellEnvInspection {
  final String? sourceLabel;
  final String? proxyEndpoint;
  final int? targetPort;
  final bool pointsToDeadLocalPort;
  final bool missingLoopbackNoProxy;
  final String summaryLabel;
  final String detailExplanation;

  const HostShellEnvInspection({
    this.sourceLabel,
    this.proxyEndpoint,
    this.targetPort,
    this.pointsToDeadLocalPort = false,
    this.missingLoopbackNoProxy = false,
    required this.summaryLabel,
    required this.detailExplanation,
  });

  static const cleanNone = HostShellEnvInspection(
    summaryLabel: '终端无写死代理残留',
    detailExplanation: '未在环境变量或终端配置文件中发现失效的写死代理端口。',
  );
}

class HostProxyRadarReport {
  final DateTime scannedAt;
  final int configuredMixedPort;
  final int effectiveMixedPort;
  final int configuredAiPort;
  final List<DetectedProxyClient> detectedClients;
  final List<HostProxyPortStatus> portStatuses;
  final HostProxyPortStatus? mainPortConflict;
  final HostProxyPortStatus? aiPortConflict;
  final int suggestedFreeMixedPort;
  final int suggestedFreeAiPort;
  final HostSystemProxyInspection systemProxy;
  final HostShellEnvInspection shellEnv;
  final String? externalTunAdapter;
  final List<String> residualStaticDns;

  const HostProxyRadarReport({
    required this.scannedAt,
    required this.configuredMixedPort,
    required this.effectiveMixedPort,
    required this.configuredAiPort,
    required this.detectedClients,
    required this.portStatuses,
    this.mainPortConflict,
    this.aiPortConflict,
    required this.suggestedFreeMixedPort,
    required this.suggestedFreeAiPort,
    required this.systemProxy,
    required this.shellEnv,
    this.externalTunAdapter,
    this.residualStaticDns = const [],
  });

  List<HostProxyPortStatus> get activePorts =>
      portStatuses.where((p) => p.isListening).toList();

  List<HostProxyPortStatus> get externalActivePorts => portStatuses
      .where((p) => p.isListening && !p.ownedByMclash)
      .toList();

  int get actionableIssueCount {
    var count = 0;
    if (mainPortConflict != null) count++;
    if (aiPortConflict != null) count++;
    if (systemProxy.pointsToDeadLocalPort || systemProxy.hijackedFromMclash) {
      count++;
    }
    if (shellEnv.pointsToDeadLocalPort || shellEnv.missingLoopbackNoProxy) {
      count++;
    }
    if (externalTunAdapter != null && externalTunAdapter!.isNotEmpty) {
      count++;
    }
    if (residualStaticDns.isNotEmpty) count++;
    return count;
  }

  String get headlineSummary {
    final issues = actionableIssueCount;
    if (issues > 0) {
      return '检测到 $issues 项代理冲突或环境残留，可点击下方按钮一键修复';
    }
    if (detectedClients.isNotEmpty || externalActivePorts.isNotEmpty) {
      final names = detectedClients.map((c) => c.name).toSet().join(' / ');
      final label = names.isNotEmpty ? names : '外部本地代理端口';
      return '检测到本机并存代理（$label），当前端口无冲突，可安全并存';
    }
    return '本机代理环境干净，端口无占用冲突、无死代理残留';
  }

  String formatForDiagnosticLog() {
    final buf = StringBuffer();
    buf.writeln('扫描结论  : $headlineSummary');
    if (detectedClients.isEmpty) {
      buf.writeln('第三方软件: 未检测到其他运行中的代理/VPN进程');
    } else {
      buf.writeln(
        '第三方软件: ${detectedClients.map((c) => "${c.name}[${c.categoryLabel}]").join(", ")}',
      );
    }
    final activeSummary = activePorts.isEmpty
        ? '无本地活跃代理端口'
        : activePorts
              .map(
                (p) =>
                    ':${p.port}(${p.ownerLabel}${p.hasConflictWithMclash ? ",冲突!" : ""})',
              )
              .join(', ');
    buf.writeln('活跃端口表: $activeSummary');
    buf.writeln('系统代理态: ${systemProxy.summaryLabel}');
    buf.writeln('终端环境态: ${shellEnv.summaryLabel}');
    if (residualStaticDns.isNotEmpty) {
      buf.writeln('静态DNS残余: ${residualStaticDns.join(", ")}');
    }
    return buf.toString().trimRight();
  }
}

/// 非侵入式本机代理梯子环境、系统代理残留与全端口冲突扫描器。
///
/// 设计红线：
/// - 只做本机只读查询与 `127.0.0.1` 毫秒级端口连通性探测，绝不向外部代理发送业务请求，绝不惊扰其他运行中软件；
/// - 完整覆盖 macOS (`ps` / `lsof` / `scutil --proxy` / `networksetup` / `~/.zshrc`)、
///   Windows (`tasklist` / `netstat` / `reg query`) 与 Linux (`ps` / `gsettings` / `~/.bashrc`)。
class HostProxyEnvironmentScanner {
  static const List<(int port, String hint)> commonKnownProxyPorts = [
    (7890, 'Clash 默认混合端口'),
    (7891, 'Clash SOCKS 端口'),
    (7892, 'Clash 备用端口'),
    (7897, 'Clash Verge 默认端口'),
    (7898, 'Clash Verge SOCKS'),
    (7899, 'Clash Verge HTTP'),
    (1080, '通用 SOCKS5 端口'),
    (1087, 'ClashX / Shadowsocks HTTP'),
    (10808, 'v2rayN SOCKS 端口'),
    (10809, 'v2rayN HTTP 端口'),
    (20171, 'v2rayA 默认端口'),
    (6152, 'Surge HTTP 端口'),
    (6153, 'Surge SOCKS 端口'),
    (27890, 'AI 护航默认专口'),
    (27891, 'AI 护航并存专口'),
  ];

  static const List<(String id, String name, String category, List<String> tokens)>
  _knownClientSignatures = [
    (
      'clash_verge',
      'Clash Verge',
      '梯子代理',
      ['verge-mihomo', 'clash-verge', 'clash verge'],
    ),
    (
      'clashx',
      'ClashX / Pro',
      '梯子代理',
      ['clashx', 'com.west2online.clashx'],
    ),
    (
      'cfw_nyanpasu',
      'Clash Nyanpasu / CFW',
      '梯子代理',
      ['clash-nyanpasu', 'nyanpasu', 'clash for windows'],
    ),
    (
      'surge',
      'Surge',
      '梯子代理',
      ['surge', 'surge-dhcp'],
    ),
    (
      'shadowrocket',
      'Shadowrocket / Loon / QX',
      '梯子代理',
      ['shadowrocket', 'quantumult', 'loon'],
    ),
    (
      'v2ray',
      'v2rayN / V2rayU / Xray',
      '梯子代理',
      ['v2rayn', 'v2rayu', 'xray', 'v2ray'],
    ),
    (
      'singbox_hiddify',
      'Sing-box / Hiddify / Nekoray',
      '梯子代理',
      ['sing-box', 'hiddify', 'nekobox', 'nekoray'],
    ),
    (
      'proxifier',
      'Proxifier',
      '流量劫持工具',
      ['proxifier'],
    ),
    (
      'tailscale',
      'Tailscale',
      '异地组网/VPN',
      ['tailscaled', 'tailscale', 'ipnextension'],
    ),
    (
      'zerotier_wireguard',
      'ZeroTier / WireGuard',
      '异地组网/VPN',
      ['zerotier-one', 'wireguard-go', 'wireguard'],
    ),
    (
      'corp_vpn',
      '企业办公 VPN (Cisco/GP/Forti/EasyConnect)',
      '异地组网/VPN',
      ['vpnagentd', 'pangps', 'fortitray', 'easyconnect', 'sangfor'],
    ),
  ];

  final RadarProcessRunner _runProcess;
  final RadarPortProbe _probePort;
  final PortBindCheck _canBindPort;
  final RadarFileReader _readFile;
  final Map<String, String>? _envOverride;
  final String? _platformOverride;
  final Future<List<NetworkInterface>> Function()? _interfaceLister;

  HostProxyEnvironmentScanner({
    RadarProcessRunner? runner,
    RadarPortProbe? portProbe,
    PortBindCheck? canBindPort,
    RadarFileReader? fileReader,
    Map<String, String>? envOverride,
    String? platformOverride,
    Future<List<NetworkInterface>> Function()? interfaceLister,
  }) : _runProcess = runner ?? _defaultRunProcess,
       _probePort = portProbe ?? _defaultProbePort,
       _canBindPort = canBindPort ?? _defaultCanBindPort,
       _readFile = fileReader ?? _defaultReadFile,
       _envOverride = envOverride,
       _platformOverride = platformOverride,
       _interfaceLister = interfaceLister;

  static Future<ProcessResult> _defaultRunProcess(
    String exe,
    List<String> args,
  ) {
    return Process.run(exe, args).timeout(const Duration(milliseconds: 1500));
  }

  static Future<bool> _defaultProbePort(int port) async {
    if (port <= 0 || port > 65535) return false;
    Socket? socket;
    try {
      socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(milliseconds: 85),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  static Future<bool> _defaultCanBindPort(int port) async {
    if (port <= 0 || port > 65535) return false;
    ServerSocket? srv;
    try {
      srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      return true;
    } catch (_) {
      return false;
    } finally {
      await srv?.close();
    }
  }

  static Future<String?> _defaultReadFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final len = await file.length();
      if (len > 96 * 1024) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  String get _os => _platformOverride ?? Platform.operatingSystem;

  Map<String, String> get _env => _envOverride ?? Platform.environment;

  /// 查找一个保证空闲、不与常见梯子端口碰撞的本地混合代理端口。
  Future<int> findCleanMixedPort({
    int preferredStart = 7892,
    Set<int> exclude = const {},
  }) async {
    const candidates = [
      7892,
      7893,
      7894,
      17890,
      17891,
      17892,
      17893,
      27880,
    ];
    for (final c in [preferredStart, ...candidates]) {
      if (c <= 0 || exclude.contains(c)) continue;
      if (!await _probePort(c) && await _canBindPort(c)) {
        return c;
      }
    }
    return 17890;
  }

  Future<int> findCleanAiPort({
    int preferredStart = 27891,
    Set<int> exclude = const {},
  }) async {
    for (var c = preferredStart; c < preferredStart + 20; c++) {
      if (c == 7890 || c == 7891 || exclude.contains(c)) continue;
      if (!await _probePort(c) && await _canBindPort(c)) {
        return c;
      }
    }
    return 27891;
  }

  Future<HostProxyRadarReport> scan({
    required bool mclashRunning,
    required bool mclashSystemProxyExpected,
    required bool mclashTunActive,
    required bool aiShieldEnabled,
    required int configuredMixedPort,
    required int effectiveMixedPort,
    required int configuredAiPort,
    int? activeAiPort,
  }) async {
    final now = DateTime.now();
    // 在无注入的纯 Widget 测试沙箱下快速返回干净快照，防止 FakeAsync 定时器阻塞。
    if (_platformOverride == null &&
        _envOverride == null &&
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return HostProxyRadarReport(
        scannedAt: now,
        configuredMixedPort: configuredMixedPort,
        effectiveMixedPort: effectiveMixedPort,
        configuredAiPort: configuredAiPort,
        detectedClients: const [],
        portStatuses: const [],
        suggestedFreeMixedPort: 7892,
        suggestedFreeAiPort: 27891,
        systemProxy: HostSystemProxyInspection.cleanDisabled,
        shellEnv: HostShellEnvInspection.cleanNone,
      );
    }

    // 1. 扫描运行中的代理/组网客户端进程
    final detectedClients = await _scanRunningProxyProcesses();

    // 2. 并行扫描配置端口 + 常见本地梯子端口
    final portHints = <int, String>{
      for (final item in commonKnownProxyPorts) item.$1: item.$2,
    };
    portHints[configuredMixedPort] = 'Mclash 配置主端口';
    if (effectiveMixedPort != configuredMixedPort) {
      portHints[effectiveMixedPort] = 'Mclash 当前并存主端口';
    }
    portHints[configuredAiPort] = 'Mclash AI 护航专口';
    if (activeAiPort != null) {
      portHints[activeAiPort] = 'Mclash 当前 AI 专口';
    }

    final sortedPorts = portHints.keys.toList()..sort();
    final listeningResults = await Future.wait(
      sortedPorts.map((p) async => (port: p, open: await _probePort(p))),
    );
    final openPortSet = <int>{
      for (final r in listeningResults)
        if (r.open) r.port,
    };

    // 对打开的端口查询真实持有进程名（macOS/Linux lsof，Windows netstat+tasklist）
    final portOwnerCmds = await _resolveListeningPortOwners(openPortSet);

    final portStatuses = <HostProxyPortStatus>[];
    HostProxyPortStatus? mainPortConflict;
    HostProxyPortStatus? aiPortConflict;

    for (final p in sortedPorts) {
      final isOpen = openPortSet.contains(p);
      final isMainTarget = p == configuredMixedPort;
      final isAiTarget = p == configuredAiPort;
      final rawCmd = portOwnerCmds[p] ?? '';
      final cmdLower = rawCmd.toLowerCase();

      bool ownedByMclash = false;
      if (isOpen && mclashRunning) {
        if (rawCmd.isNotEmpty) {
          ownedByMclash = _isMclashProcessName(cmdLower);
        } else {
          // macOS 普通用户 lsof 看不到 root 特权 helper 持有的端口：
          // 若 Mclash 特权模式正在运行且无外部同名梯子占该默认口，按实际生效端口归属。
          if (p == effectiveMixedPort ||
              (aiShieldEnabled && p == (activeAiPort ?? configuredAiPort))) {
            final likelyVergeDefault =
                (p == 7890 || p == 7897) &&
                detectedClients.any((c) => c.id == 'clash_verge') &&
                effectiveMixedPort != p;
            ownedByMclash = !likelyVergeDefault;
          }
        }
      }

      final String ownerLabel;
      if (!isOpen) {
        ownerLabel = '空闲可用';
      } else if (ownedByMclash) {
        ownerLabel = (p == (activeAiPort ?? configuredAiPort) && aiShieldEnabled)
            ? 'Mclash AI 专口'
            : 'Mclash 主端口';
      } else {
        ownerLabel = _friendlyOwnerFromCmdOrHint(
          rawCmd: rawCmd,
          port: p,
          detectedClients: detectedClients,
        );
      }

      final hasConflict =
          isOpen && !ownedByMclash && (isMainTarget || (aiShieldEnabled && isAiTarget));

      final status = HostProxyPortStatus(
        port: p,
        isListening: isOpen,
        isMclashMainTarget: isMainTarget,
        isMclashAiTarget: isAiTarget,
        ownedByMclash: ownedByMclash,
        hasConflictWithMclash: hasConflict,
        ownerLabel: ownerLabel,
        roleHint: portHints[p] ?? '本地代理端口',
      );
      portStatuses.add(status);
      if (isMainTarget && isOpen && !ownedByMclash) {
        mainPortConflict = status;
      }
      if (isAiTarget && isOpen && !ownedByMclash) {
        aiPortConflict = status;
      }
    }

    // 3. 系统级代理检查（含残留死端口探测）
    final systemProxy = await _inspectSystemProxy(
      openPortSet: openPortSet,
      mclashRunning: mclashRunning,
      mclashSystemProxyExpected: mclashSystemProxyExpected,
      effectiveMixedPort: effectiveMixedPort,
    );

    // 4. 终端环境变量与 ~/.zshrc 死端口检查
    final shellEnv = await _inspectShellProxyEnv(openPortSet: openPortSet);

    // 5. 外部虚拟网卡 (TUN) 与静态残留 DNS 检查
    final externalTun =
        await AiShieldConflictDetector.detectExternalTunConflict(
          mclashTunActive: mclashTunActive,
          interfaceLister: _interfaceLister,
        );
    final residualDns = await _inspectResidualStaticDns(
      mclashTunActive: mclashTunActive,
      detectedClients: detectedClients,
    );

    final freeMixed = await findCleanMixedPort(
      exclude: {configuredAiPort, ?activeAiPort},
    );
    final freeAi = await findCleanAiPort(
      exclude: {configuredMixedPort, effectiveMixedPort},
    );

    return HostProxyRadarReport(
      scannedAt: now,
      configuredMixedPort: configuredMixedPort,
      effectiveMixedPort: effectiveMixedPort,
      configuredAiPort: configuredAiPort,
      detectedClients: detectedClients,
      portStatuses: portStatuses,
      mainPortConflict: mainPortConflict,
      aiPortConflict: aiPortConflict,
      suggestedFreeMixedPort: freeMixed,
      suggestedFreeAiPort: freeAi,
      systemProxy: systemProxy,
      shellEnv: shellEnv,
      externalTunAdapter: externalTun,
      residualStaticDns: residualDns,
    );
  }

  static bool _isMclashProcessName(String lower) {
    return lower.contains('flclashcore') ||
        lower.contains('com.follow.mclash') ||
        lower == 'mclash' ||
        lower == 'mclash.exe';
  }

  static String _friendlyOwnerFromCmdOrHint({
    required String rawCmd,
    required int port,
    required List<DetectedProxyClient> detectedClients,
  }) {
    final lower = rawCmd.toLowerCase();
    if (lower.isNotEmpty) {
      for (final sig in _knownClientSignatures) {
        if (sig.$4.any(lower.contains)) {
          return sig.$2;
        }
      }
      if (!_isMclashProcessName(lower)) {
        return rawCmd;
      }
    }
    if ((port == 7897 || port == 7898 || port == 7899 || port == 7890) &&
        detectedClients.any((c) => c.id == 'clash_verge')) {
      return 'Clash Verge';
    }
    if ((port == 6152 || port == 6153) &&
        detectedClients.any((c) => c.id == 'surge')) {
      return 'Surge';
    }
    if ((port == 10808 || port == 10809) &&
        detectedClients.any((c) => c.id == 'v2ray')) {
      return 'v2rayN / Xray';
    }
    if ((port == 7890 || port == 1087) &&
        detectedClients.any((c) => c.id == 'clashx')) {
      return 'ClashX';
    }
    return '其他本地代理';
  }

  Future<List<DetectedProxyClient>> _scanRunningProxyProcesses() async {
    final lines = <String>[];
    try {
      if (_os == 'windows') {
        final res = await _runProcess('tasklist', ['/FO', 'CSV', '/NH']);
        if (res.exitCode == 0) {
          for (final raw in res.stdout.toString().split('\n')) {
            final row = raw.trim();
            if (row.startsWith('"')) {
              final end = row.indexOf('"', 1);
              if (end > 1) lines.add(row.substring(1, end));
            }
          }
        }
      } else if (_os == 'macos' || _os == 'linux') {
        final res = await _runProcess('/bin/ps', ['-axo', 'comm=']);
        if (res.exitCode == 0) {
          lines.addAll(
            res.stdout
                .toString()
                .split('\n')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty),
          );
        }
      }
    } catch (_) {}

    final found = <String, DetectedProxyClient>{};
    for (final rawProc in lines) {
      final baseName = rawProc.split(RegExp(r'[/\\]')).last.trim();
      final lower = baseName.toLowerCase();
      if (lower.isEmpty ||
          _isMclashProcessName(lower) ||
          lower == 'clash-verge-service' ||
          lower == 'clash-verge-service.exe') {
        continue;
      }
      for (final sig in _knownClientSignatures) {
        if (found.containsKey(sig.$1)) continue;
        final matched = sig.$4.any((tok) {
          if (tok == 'surge') {
            return lower == 'surge' ||
                lower == 'surge.exe' ||
                lower.startsWith('surge-');
          }
          return lower.contains(tok);
        });
        if (matched) {
          found[sig.$1] = DetectedProxyClient(
            id: sig.$1,
            name: sig.$2,
            categoryLabel: sig.$3,
            processHint: baseName,
          );
        }
      }
    }
    return found.values.toList();
  }

  Future<Map<int, String>> _resolveListeningPortOwners(
    Set<int> openPorts,
  ) async {
    if (openPorts.isEmpty) return const {};
    final owners = <int, String>{};
    try {
      if (_os == 'macos' || _os == 'linux') {
        final portSpec = openPorts.map((p) => ':$p').join(',');
        final res = await _runProcess('/usr/sbin/lsof', [
          '-nP',
          '-iTCP$portSpec',
          '-sTCP:LISTEN',
          '-FcPn',
        ]);
        String currentCmd = '';
        for (final line in res.stdout.toString().split('\n')) {
          if (line.startsWith('c') && line.length > 1) {
            currentCmd = line.substring(1).trim();
          } else if (line.startsWith('n') && currentCmd.isNotEmpty) {
            final idx = line.lastIndexOf(':');
            if (idx > 0) {
              final p = int.tryParse(line.substring(idx + 1).trim());
              if (p != null && openPorts.contains(p)) {
                owners.putIfAbsent(p, () => currentCmd);
              }
            }
          }
        }
        if (_os == 'macos' && owners.length < openPorts.length) {
          final ns = await _runProcess('/usr/sbin/netstat', [
            '-anv',
            '-p',
            'tcp',
          ]);
          for (final rawLine in ns.stdout.toString().split('\n')) {
            if (!rawLine.contains('LISTEN')) continue;
            for (final p in openPorts) {
              if (owners.containsKey(p) || !rawLine.contains('.$p ')) continue;
              final procMatch = RegExp(
                r'\s([A-Za-z0-9_.\-]+):\d+\s',
              ).firstMatch(rawLine);
              final procName = procMatch?.group(1)?.trim() ?? '';
              if (procName.isNotEmpty) {
                owners[p] = procName.toLowerCase().startsWith(
                          'com.follow.mclas',
                        )
                    ? 'com.follow.mclash.core'
                    : procName;
              }
            }
          }
        }
      } else if (_os == 'windows') {
        final pidByPort = <int, int>{};
        final netstat = await _runProcess('netstat', ['-ano', '-p', 'TCP']);
        for (final line in netstat.stdout.toString().split('\n')) {
          final cols = line.trim().split(RegExp(r'\s+'));
          if (cols.length >= 5 && cols[0].toUpperCase() == 'TCP') {
            final local = cols[1];
            final idx = local.lastIndexOf(':');
            if (idx <= 0) continue;
            final p = int.tryParse(local.substring(idx + 1));
            if (p == null || !openPorts.contains(p)) continue;
            if (cols[3].toUpperCase() == 'LISTENING' ||
                cols[2] == '0.0.0.0:0' ||
                cols[2] == '[::]:0') {
              final pid = int.tryParse(cols.last);
              if (pid != null && pid > 0) pidByPort.putIfAbsent(p, () => pid);
            }
          }
        }
        if (pidByPort.isNotEmpty) {
          final tl = await _runProcess('tasklist', ['/FO', 'CSV', '/NH']);
          final nameByPid = <int, String>{};
          for (final raw in tl.stdout.toString().split('\n')) {
            final parts = raw.trim().split('","');
            if (parts.length >= 2) {
              final name = parts[0].replaceAll('"', '').trim();
              final pid = int.tryParse(parts[1].replaceAll('"', '').trim());
              if (pid != null && name.isNotEmpty) nameByPid[pid] = name;
            }
          }
          pidByPort.forEach((port, pid) {
            final name = nameByPid[pid];
            if (name != null) owners[port] = name;
          });
        }
      }
    } catch (_) {}
    return owners;
  }

  Future<HostSystemProxyInspection> _inspectSystemProxy({
    required Set<int> openPortSet,
    required bool mclashRunning,
    required bool mclashSystemProxyExpected,
    required int effectiveMixedPort,
  }) async {
    String? httpEp;
    String? httpsEp;
    String? socksEp;
    String? pacUrl;

    try {
      if (_os == 'macos') {
        final res = await _runProcess('/usr/sbin/scutil', ['--proxy']);
        if (res.exitCode == 0) {
          final kv = <String, String>{};
          for (final line in res.stdout.toString().split('\n')) {
            final idx = line.indexOf(':');
            if (idx <= 0) continue;
            kv[line.substring(0, idx).trim()] = line.substring(idx + 1).trim();
          }
          if (kv['HTTPEnable'] == '1' && (kv['HTTPProxy'] ?? '').isNotEmpty) {
            httpEp = '${kv['HTTPProxy']}:${kv['HTTPPort'] ?? ''}';
          }
          if (kv['HTTPSEnable'] == '1' && (kv['HTTPSProxy'] ?? '').isNotEmpty) {
            httpsEp = '${kv['HTTPSProxy']}:${kv['HTTPSPort'] ?? ''}';
          }
          if (kv['SOCKSEnable'] == '1' && (kv['SOCKSProxy'] ?? '').isNotEmpty) {
            socksEp = '${kv['SOCKSProxy']}:${kv['SOCKSPort'] ?? ''}';
          }
          if (kv['ProxyAutoConfigEnable'] == '1') {
            pacUrl = kv['ProxyAutoConfigURLString'];
          }
        }
      } else if (_os == 'windows') {
        final res = await _runProcess('reg', [
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        ]);
        if (res.exitCode == 0) {
          bool enabled = false;
          String? server;
          for (final raw in res.stdout.toString().split('\n')) {
            final line = raw.trim();
            if (line.startsWith('ProxyEnable')) {
              enabled = line.endsWith('0x1') || line.endsWith('1');
            } else if (line.startsWith('ProxyServer')) {
              final parts = line.split(RegExp(r'\s+REG_\w+\s+'));
              if (parts.length >= 2) server = parts.last.trim();
            } else if (line.startsWith('AutoConfigURL')) {
              final parts = line.split(RegExp(r'\s+REG_\w+\s+'));
              if (parts.length >= 2) pacUrl = parts.last.trim();
            }
          }
          if (enabled && server != null && server.isNotEmpty) {
            httpEp = server;
            httpsEp = server;
          }
        }
      } else if (_os == 'linux') {
        final modeRes = await _runProcess('gsettings', [
          'get',
          'org.gnome.system.proxy',
          'mode',
        ]);
        final mode = modeRes.stdout.toString().replaceAll("'", '').trim();
        if (mode == 'manual') {
          final hostRes = await _runProcess('gsettings', [
            'get',
            'org.gnome.system.proxy.http',
            'host',
          ]);
          final portRes = await _runProcess('gsettings', [
            'get',
            'org.gnome.system.proxy.http',
            'port',
          ]);
          final h = hostRes.stdout.toString().replaceAll("'", '').trim();
          final p = portRes.stdout.toString().trim();
          if (h.isNotEmpty && p.isNotEmpty && p != '0') {
            httpEp = '$h:$p';
          }
        }
      }
    } catch (_) {}

    final primaryEp = httpEp ?? httpsEp ?? socksEp;
    final anyEnabled = primaryEp != null || (pacUrl != null && pacUrl.isNotEmpty);
    if (!anyEnabled) {
      if (mclashRunning && mclashSystemProxyExpected) {
        return const HostSystemProxyInspection(
          anyEnabled: false,
          hijackedFromMclash: true,
          summaryLabel: '系统代理意外关闭',
          detailExplanation:
              'Mclash 日常代理已开启，但操作系统全局代理当前处于关闭状态，浏览器流量未进入代理。可点击一键重新接管。',
        );
      }
      return HostSystemProxyInspection.cleanDisabled;
    }

    int? localPort;
    if (primaryEp != null) {
      final parsed = _extractLocalhostPort(primaryEp);
      localPort = parsed;
    }

    bool deadLocal = false;
    if (localPort != null) {
      final isOpen = openPortSet.contains(localPort) || await _probePort(localPort);
      deadLocal = !isOpen;
    }

    if (deadLocal && localPort != null) {
      return HostSystemProxyInspection(
        anyEnabled: true,
        httpEndpoint: httpEp,
        httpsEndpoint: httpsEp,
        socksEndpoint: socksEp,
        pacUrl: pacUrl,
        primaryLocalPort: localPort,
        pointsToDeadLocalPort: true,
        summaryLabel: '残留死代理 (127.0.0.1:$localPort 未监听)',
        detailExplanation:
            '系统代理仍指向本地端口 :$localPort，但目前没有任何软件监听该端口（通常是上次某款梯子强退残留），这会导致浏览器打不开任何网页！点击下方按钮即可一键清除恢复上网。',
      );
    }

    final hijacked =
        mclashRunning &&
        mclashSystemProxyExpected &&
        (localPort != effectiveMixedPort);
    if (hijacked) {
      final targetDesc = primaryEp ?? 'PAC 自动脚本';
      return HostSystemProxyInspection(
        anyEnabled: true,
        httpEndpoint: httpEp,
        httpsEndpoint: httpsEp,
        socksEndpoint: socksEp,
        pacUrl: pacUrl,
        primaryLocalPort: localPort,
        hijackedFromMclash: true,
        summaryLabel: '已被其他软件改写 ($targetDesc)',
        detailExplanation:
            'Mclash 日常代理期望使用 :$effectiveMixedPort，但系统代理当前指向 $targetDesc。若希望浏览器走 Mclash，可一键切回；若希望保持双梯子并存，开启 AI 护航并存模式即可。',
      );
    }

    final targetDesc = primaryEp ?? 'PAC 脚本';
    final ownedDesc =
        (mclashRunning && localPort == effectiveMixedPort)
        ? '已由 Mclash (:$effectiveMixedPort) 正常接管'
        : '正由外部梯子 ($targetDesc) 正常接管';
    return HostSystemProxyInspection(
      anyEnabled: true,
      httpEndpoint: httpEp,
      httpsEndpoint: httpsEp,
      socksEndpoint: socksEp,
      pacUrl: pacUrl,
      primaryLocalPort: localPort,
      summaryLabel: ownedDesc,
      detailExplanation: (mclashRunning && localPort == effectiveMixedPort)
          ? '操作系统 HTTP / HTTPS / SOCKS 代理均已指向 Mclash 活跃端口 :$effectiveMixedPort。'
          : '系统代理当前指向活跃的本地代理 ($targetDesc)，连通正常。',
    );
  }

  Future<HostShellEnvInspection> _inspectShellProxyEnv({
    required Set<int> openPortSet,
  }) async {
    String? sourceLabel;
    String? rawProxyVal;
    String? rawNoProxyVal = _env['NO_PROXY'] ?? _env['no_proxy'];

    for (final key in const [
      'HTTPS_PROXY',
      'https_proxy',
      'HTTP_PROXY',
      'http_proxy',
      'ALL_PROXY',
      'all_proxy',
    ]) {
      final v = _env[key]?.trim();
      if (v != null && v.isNotEmpty) {
        rawProxyVal = v;
        sourceLabel = '当前系统环境变量 ($key)';
        break;
      }
    }

    if (rawProxyVal == null && (_os == 'macos' || _os == 'linux')) {
      final home = _env['HOME']?.trim();
      if (home != null && home.isNotEmpty) {
        for (final rcName in const [
          '.zshrc',
          '.zprofile',
          '.bashrc',
          '.bash_profile',
        ]) {
          final content = await _readFile('$home/$rcName');
          if (content == null || content.isEmpty) continue;
          for (final rawLine in content.split('\n')) {
            final line = rawLine.trim();
            if (line.isEmpty || line.startsWith('#')) continue;
            final proxyMatch = RegExp(
              r'^(?:export\s+)?(https_proxy|http_proxy|all_proxy|HTTPS_PROXY|HTTP_PROXY|ALL_PROXY)\s*=\s*["\x27]?([^"\x27#\s]+)',
            ).firstMatch(line);
            if (proxyMatch != null && rawProxyVal == null) {
              rawProxyVal = proxyMatch.group(2)?.trim();
              sourceLabel = '~/$rcName';
            }
            final noProxyMatch = RegExp(
              r'^(?:export\s+)?(no_proxy|NO_PROXY)\s*=\s*["\x27]?([^"\x27#\s]+)',
            ).firstMatch(line);
            if (noProxyMatch != null) {
              rawNoProxyVal ??= noProxyMatch.group(2)?.trim();
            }
          }
          if (rawProxyVal != null) break;
        }
      }
    }

    if (rawProxyVal == null || rawProxyVal.isEmpty) {
      return HostShellEnvInspection.cleanNone;
    }

    final localPort = _extractLocalhostPort(rawProxyVal);
    bool deadLocal = false;
    if (localPort != null) {
      final isOpen = openPortSet.contains(localPort) || await _probePort(localPort);
      deadLocal = !isOpen;
    }

    final noProxyLower = (rawNoProxyVal ?? '').toLowerCase();
    final missingLoopback =
        rawNoProxyVal != null &&
        rawNoProxyVal.isNotEmpty &&
        !noProxyLower.contains('127.0.0.1') &&
        !noProxyLower.contains('localhost');

    if (deadLocal && localPort != null) {
      return HostShellEnvInspection(
        sourceLabel: sourceLabel,
        proxyEndpoint: rawProxyVal,
        targetPort: localPort,
        pointsToDeadLocalPort: true,
        missingLoopbackNoProxy: missingLoopback,
        summaryLabel: '$sourceLabel 指向死端口 :$localPort',
        detailExplanation:
            '发现 $sourceLabel 中写死了代理地址 ($rawProxyVal)，但本地端口 :$localPort 未开启！这会导致终端 git / curl / npm / Claude CLI 报 Connection refused。请删除该行或更新为当前活跃端口。',
      );
    }

    if (missingLoopback) {
      return HostShellEnvInspection(
        sourceLabel: sourceLabel,
        proxyEndpoint: rawProxyVal,
        targetPort: localPort,
        missingLoopbackNoProxy: true,
        summaryLabel: '$sourceLabel 缺少本地回环豁免 (NO_PROXY)',
        detailExplanation:
            '$sourceLabel 配置了终端代理，但 NO_PROXY 未包含 127.0.0.1,localhost，可能导致本地开发服务或 IDE 插件请求被误转发进代理。',
      );
    }

    return HostShellEnvInspection(
      sourceLabel: sourceLabel,
      proxyEndpoint: rawProxyVal,
      targetPort: localPort,
      summaryLabel: '已配置终端代理 ($sourceLabel -> ${localPort != null ? ":$localPort" : "自定义"})',
      detailExplanation: '检测到 $sourceLabel 指向活跃代理端口，连通状态正常。',
    );
  }

  Future<List<String>> _inspectResidualStaticDns({
    required bool mclashTunActive,
    required List<DetectedProxyClient> detectedClients,
  }) async {
    if (_os != 'macos' || mclashTunActive || detectedClients.isNotEmpty) {
      return const [];
    }
    try {
      final res = await _runProcess('/usr/sbin/networksetup', [
        '-getdnsservers',
        'Wi-Fi',
      ]);
      if (res.exitCode != 0) return const [];
      final out = res.stdout.toString().trim();
      if (out.contains("aren't any DNS Servers")) return const [];
      final poisoned = <String>[];
      for (final line in out.split('\n')) {
        final ip = line.trim();
        if (ip.startsWith('198.18.') ||
            ip.startsWith('172.19.') ||
            ip == '127.0.0.1') {
          poisoned.add(ip);
        }
      }
      return poisoned;
    } catch (_) {
      return const [];
    }
  }

  static int? _extractLocalhostPort(String raw) {
    var cleaned = raw.trim();
    if (cleaned.contains('=')) {
      // Windows `http=127.0.0.1:7890;https=127.0.0.1:7890`
      cleaned = cleaned.split(';').first.split('=').last.trim();
    }
    if (!cleaned.contains('://')) {
      cleaned = 'http://$cleaned';
    }
    final uri = Uri.tryParse(cleaned);
    if (uri == null || !uri.hasPort) return null;
    final host = uri.host.toLowerCase();
    if (host == '127.0.0.1' || host == 'localhost' || host == '::1') {
      return uri.port;
    }
    return null;
  }
}

@visibleForTesting
int? debugExtractLocalhostPort(String raw) =>
    HostProxyEnvironmentScanner._extractLocalhostPort(raw);
