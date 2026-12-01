import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

String chooseGlobalRoute({
  required Profile profile,
  required List<Group> groups,
  Iterable<String?> preferredGroups = const [],
}) {
  final global = groups.getGroup(GroupName.GLOBAL.name);
  if (global == null || global.type != GroupType.Selector) {
    throw StateError('当前配置没有可选择的全局出口');
  }
  final members = global.all.map((proxy) => proxy.name).toSet();
  final saved = profile.selectedMap[GroupName.GLOBAL.name];
  bool isUsableRoute(String? name, {bool allowExplicitBypass = false}) {
    if (name == null ||
        name == GroupName.GLOBAL.name ||
        !members.contains(name)) {
      return false;
    }
    final visited = <String>{};
    String? current = name;
    var selectedBy = GroupName.GLOBAL.name;
    while (current != null && current.isNotEmpty && visited.add(current)) {
      final group = groups.getGroup(current);
      if (group != null) {
        // These engine policies do not expose one stable selected leaf.
        if (group.type == GroupType.LoadBalance ||
            group.type == GroupType.Relay) {
          return group.all.isNotEmpty;
        }
        final selected = profile.selectedMap[group.name];
        if (group.type == GroupType.Selector &&
            selected?.isNotEmpty == true &&
            (selected != group.now ||
                !group.all.any((proxy) => proxy.name == selected))) {
          return false;
        }
        if (!group.all.any((proxy) => proxy.name == group.now)) return false;
        selectedBy = group.name;
        current = group.now;
        continue;
      }
      for (final group in groups) {
        for (final proxy in group.all) {
          if (proxy.name != current) continue;
          final type = proxy.type.toLowerCase();
          if (type == 'compatible') return false;
          if (const {'direct', 'reject', 'pass'}.contains(type)) {
            return allowExplicitBypass &&
                profile.selectedMap[selectedBy] == current;
          }
          return true;
        }
      }
      return false;
    }
    return false;
  }

  if (saved != null && saved.isNotEmpty) {
    if (isUsableRoute(saved, allowExplicitBypass: true)) return saved;
    if (!members.contains(saved) && isUsableRoute(profile.currentGroupName)) {
      return profile.currentGroupName!;
    }
    throw StateError('原全局出口或其内部节点已失效，请重新选择有效节点');
  }
  for (final name in [profile.currentGroupName, ...preferredGroups]) {
    if (isUsableRoute(name)) return name!;
  }
  final selected = profile.selectedMap.keys.where(isUsableRoute).toList();
  if (selected.length == 1) return selected.single;
  throw StateError('请先在代理页面选择要用于全局模式的代理组');
}
