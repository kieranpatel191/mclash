import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final activeLaneRoutesProvider =
    NotifierProvider<ActiveLaneRoutes, Map<LaneScene, String>>(
      ActiveLaneRoutes.new,
    );

class ActiveLaneRoutes extends Notifier<Map<LaneScene, String>> {
  @override
  Map<LaneScene, String> build() {
    ref.listen(currentProfileIdProvider, (_, _) => state = const {});
    return const {};
  }

  void replace(Map<LaneScene, String> routes) =>
      state = Map.unmodifiable(routes);
}

String? resolveLaneExit(String? route, List<Group> groups) {
  final visited = <String>{};
  while (route != null && route.isNotEmpty && visited.add(route)) {
    final group = groups.getGroup(route);
    if (group == null) return route == 'COMPATIBLE' ? 'DIRECT' : route;
    route = group.now;
  }
  return null;
}
