import 'package:connectivity_plus/connectivity_plus.dart';

/// Tracks physical network availability and post-wake / post-Wi-Fi-rebind settle
/// windows so local Wi-Fi flaps never masquerade as proxy-node failures or trigger
/// false Fail-Closed circuit-breaker states.
class NetworkConnectivityGuard {
  NetworkConnectivityGuard._();

  static final NetworkConnectivityGuard instance = NetworkConnectivityGuard._();

  bool _physicalOffline = false;
  DateTime? _settlingUntil;
  final Map<String, int> _consecutiveNegativeDelays = <String, int>{};

  /// Under TUN (`深度代理`), the OS virtual adapter reports `ConnectivityResult.vpn`
  /// even when physical Wi-Fi/Ethernet completely disconnects. Require a real
  /// non-VPN transport whenever Mclash's own TUN is active.
  static bool hasPhysicalConnectivity(
    List<ConnectivityResult> results, {
    required bool tunActive,
  }) {
    return results.any(
      (r) =>
          r != ConnectivityResult.none &&
          (!tunActive || r != ConnectivityResult.vpn),
    );
  }

  bool get isPhysicalOffline => _physicalOffline;

  bool get isSettling =>
      _settlingUntil != null && DateTime.now().isBefore(_settlingUntil!);

  bool get isInNetworkBlindWindow => _physicalOffline || isSettling;

  void markPhysicalConnectivity({
    required bool hasPhysical,
    Duration settleDuration = const Duration(milliseconds: 4000),
  }) {
    if (!hasPhysical) {
      _physicalOffline = true;
      _settlingUntil = null;
      return;
    }
    _physicalOffline = false;
    _settlingUntil = DateTime.now().add(settleDuration);
  }

  void markTunInterfaceRebound({
    Duration settleDuration = const Duration(milliseconds: 3500),
  }) {
    _physicalOffline = false;
    final candidate = DateTime.now().add(settleDuration);
    if (_settlingUntil == null || candidate.isAfter(_settlingUntil!)) {
      _settlingUntil = candidate;
    }
  }

  void markAppResumed({
    Duration settleDuration = const Duration(milliseconds: 3500),
  }) {
    if (_physicalOffline) return;
    final candidate = DateTime.now().add(settleDuration);
    if (_settlingUntil == null || candidate.isAfter(_settlingUntil!)) {
      _settlingUntil = candidate;
    }
  }

  void markPositiveProbe(String proxyName) {
    _physicalOffline = false;
    _consecutiveNegativeDelays.removeWhere(
      (k, _) => k == proxyName || k.startsWith('$proxyName|'),
    );
  }

  /// Guards `CoreManager.onDelay` from poisoning a known-healthy AI pinned node
  /// with `-1` during a physical Wi-Fi drop, post-wake settle window, or single
  /// unconfirmed congestion spike.
  bool shouldAcceptNegativeDelay({
    required String proxyName,
    required String? url,
    required bool isProtectedAiNode,
    required bool hadHealthyDelay,
  }) {
    if (isInNetworkBlindWindow) {
      return false;
    }
    if (!isProtectedAiNode) {
      return true;
    }
    final key = '$proxyName|${url ?? ""}';
    final count = (_consecutiveNegativeDelays[key] ?? 0) + 1;
    _consecutiveNegativeDelays[key] = count;
    if (hadHealthyDelay && count < 2) {
      return false;
    }
    return true;
  }

  void resetForTest() {
    _physicalOffline = false;
    _settlingUntil = null;
    _consecutiveNegativeDelays.clear();
  }
}
