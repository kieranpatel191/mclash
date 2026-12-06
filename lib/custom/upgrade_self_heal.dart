import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:path/path.dart' as p;

class UpgradeSelfHealOutcome {
  final bool healed;
  final bool configChanged;
  final bool shouldPersistBuild;
  final int purgedFiles;
  final Config config;

  const UpgradeSelfHealOutcome({
    required this.healed,
    required this.configChanged,
    required this.shouldPersistBuild,
    required this.purgedFiles,
    required this.config,
  });
}

/// 跨版本覆盖安装自愈引擎（Upgrade Self-Heal）：
///
/// 解决老版本（如 v0.9.18 / v0.9.20）曾出现连接故障、Fake-IP 缓存污染、熔断误报或
/// TUN 状态被回退后，用户直接覆盖安装新版本仍残留脏状态的问题。
/// 保留用户全部订阅、节点选择与测速数据库，仅在新构建号首次启动且内核连接前自动执行一次。
class UpgradeSelfHeal {
  static const int kBreakthroughSelfHealBuild = 2026120406;
  static const int kDnsLeakSelfHealBuild = 2026120601;

  static int parseBuildNumber(String rawBuild) {
    final trimmed = rawBuild.trim();
    if (trimmed.isEmpty) return 0;
    final plusIdx = trimmed.lastIndexOf('+');
    final candidate = plusIdx >= 0 ? trimmed.substring(plusIdx + 1) : trimmed;
    final digits = RegExp(r'\d+').firstMatch(candidate)?.group(0);
    if (digits == null) return 0;
    return int.tryParse(digits) ?? 0;
  }

  static Future<UpgradeSelfHealOutcome> runIfNeeded({
    required int currentBuildNumber,
    required int lastSelfHealedBuild,
    required bool hasPersistedConfig,
    required Config config,
    required String homeDirPath,
    bool isWindows = false,
  }) async {
    if (currentBuildNumber <= 0 || lastSelfHealedBuild >= currentBuildNumber) {
      return UpgradeSelfHealOutcome(
        healed: false,
        configChanged: false,
        shouldPersistBuild: false,
        purgedFiles: 0,
        config: config,
      );
    }

    // 全新首次安装（无历史持久化配置）：直接记录当前构建号，不额外改写默认初始态。
    if (!hasPersistedConfig) {
      return UpgradeSelfHealOutcome(
        healed: false,
        configChanged: false,
        shouldPersistBuild: true,
        purgedFiles: 0,
        config: config,
      );
    }

    var purgedFiles = 0;
    if (homeDirPath.trim().isNotEmpty) {
      purgedFiles += await _purgeStaleRuntimeArtifacts(homeDirPath);
    }

    var nextConfig = config;
    var configChanged = false;

    var aiShield = nextConfig.beginnerHomeProps.aiShield;
    var aiChanged = false;

    // 1. 清除升级前旧版本可能残留的紧急拉闸锁死态，避免覆盖升级后一打开仍卡在旧熔断。
    if (aiShield.emergencyKillSwitch || aiShield.killSwitchReason != null) {
      aiShield = aiShield.copyWith(
        emergencyKillSwitch: false,
        killSwitchReason: null,
      );
      aiChanged = true;
    }

    // 2. 单家宽唯一出口锁死归一化。
    if (aiShield.allowSameCountryFailover) {
      aiShield = aiShield.copyWith(allowSameCountryFailover: false);
      aiChanged = true;
    }

    // 3. 从 < 2026120406 的旧版本升级时，一次性恢复曾被瞬态误报诱导关闭的自动断网保护总开关。
    if (lastSelfHealedBuild < kBreakthroughSelfHealBuild &&
        !aiShield.strictFailClosed) {
      aiShield = aiShield.copyWith(strictFailClosed: true);
      aiChanged = true;
    }

    if (aiChanged) {
      nextConfig = nextConfig.copyWith(
        beginnerHomeProps: nextConfig.beginnerHomeProps.copyWith(
          aiShield: aiShield,
        ),
      );
      configChanged = true;
    }

    // 4. 修复 TUN 栈与历史异常回退导致的 preferredMode='deep' 但 tun.enable=false 失步。
    var nextTun = nextConfig.patchClashConfig.tun;
    var tunChanged = false;
    if (isWindows && nextTun.stack == TunStack.mixed) {
      nextTun = nextTun.copyWith(stack: TunStack.gvisor);
      tunChanged = true;
    }
    if (lastSelfHealedBuild < kBreakthroughSelfHealBuild &&
        nextConfig.beginnerHomeProps.preferredMode == 'deep' &&
        !nextTun.enable) {
      nextTun = nextTun.copyWith(enable: true);
      tunChanged = true;
    }
    if (tunChanged) {
      nextConfig = nextConfig.copyWith(
        patchClashConfig: nextConfig.patchClashConfig.copyWith(tun: nextTun),
      );
      configChanged = true;
    }

    // 5. 修复 < 2026120601 历史开启的未挂代理默认 overrideDns（曾覆盖订阅自带的 #节点组 防漏 DNS，
    //    导致 ip.net.coffee/dns 等通用海外网页触发国内递归 DNS 泄露告警）。
    if (lastSelfHealedBuild < kDnsLeakSelfHealBuild && nextConfig.overrideDns) {
      final dns = nextConfig.patchClashConfig.dns;
      final hasExplicitProxiedNs = dns.nameserver.any((s) => s.contains('#'));
      if (!dns.respectRules && !hasExplicitProxiedNs) {
        nextConfig = nextConfig.copyWith(overrideDns: false);
        configChanged = true;
      }
    }

    commonPrint.log(
      '[SELF-HEAL] 已完成跨版本覆盖升级自愈 '
      '(build $lastSelfHealedBuild -> $currentBuildNumber, '
      'purgedFiles=$purgedFiles, configChanged=$configChanged)',
      logLevel: LogLevel.warning,
    );

    return UpgradeSelfHealOutcome(
      healed: true,
      configChanged: configChanged,
      shouldPersistBuild: true,
      purgedFiles: purgedFiles,
      config: nextConfig,
    );
  }

  static Future<int> _purgeStaleRuntimeArtifacts(String homeDirPath) async {
    var deleted = 0;

    // 清理旧内核持久化的 cache.db（消除历史污染的 198.18.0.x Fake-IP 映射与失效策略缓存）
    // 与旧编译产物 config.yaml（确保首轮启动 100% 重新生成最新规则链）。
    for (final fileName in const [
      'cache.db',
      'config.yaml',
      'config.yaml.bak',
    ]) {
      try {
        final f = File(p.join(homeDirPath, fileName));
        if (await f.exists()) {
          await f.delete();
          deleted++;
        }
      } catch (_) {}
    }

    // 清理 temp 根目录下的临时校验配置（保留 temp/updates 已校验安装包目录）。
    try {
      final tempDir = Directory(p.join(homeDirPath, 'temp'));
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list(followLinks: false)) {
          if (entity is File) {
            try {
              await entity.delete();
              deleted++;
            } catch (_) {}
          }
        }
      }
    } catch (_) {}

    // 扫描 providers 目录，精准剔除断网期间写坏的 0 字节 / 截断规则集缓存（保留正常缓存文件）。
    try {
      final providersDir = Directory(p.join(homeDirPath, 'providers'));
      if (await providersDir.exists()) {
        await for (final entity in providersDir.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is File) {
            try {
              final len = await entity.length();
              if (len < 16) {
                await entity.delete();
                deleted++;
              }
            } catch (_) {}
          }
        }
      }
    } catch (_) {}

    return deleted;
  }
}
