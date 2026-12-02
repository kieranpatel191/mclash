import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

MakeRealProfileState _state(
  List<ProxyLane> lanes, {
  // 默认提供一个合法节点 US-LA-01，使绑定该名的有效专线维持原行为；
  // 传入空列表即可模拟“节点不在当前配置(失效)”的换订阅场景。
  List<Map<String, dynamic>> proxies = const [
    {'name': 'US-LA-01', 'type': 'ss', 'server': '1.2.3.4', 'port': 443},
  ],
  Map<String, dynamic>? tun,
  String? defaultTunDnsMode,
}) {
  return MakeRealProfileState(
    profilesPath: '/tmp/mclash-test',
    profileId: 1,
    rawConfig: {
      'tun': ?tun,
      'proxies': proxies,
      'proxy-groups': [
        {
          'name': 'PROXY',
          'type': 'select',
          'proxies': ['DIRECT'],
        },
      ],
      'rules': ['GEOIP,CN,DIRECT', 'MATCH,PROXY'],
    },
    realPatchConfig: const PatchClashConfig(),
    overrideDns: false,
    appendSystemDns: false,
    proxyGroups: const [],
    rules: const [],
    addedRules: const [],
    defaultUA: 'test-ua',
    lanes: lanes,
    defaultTunDnsMode: defaultTunDnsMode,
  );
}

/// 从生成的 YAML 里提取指定 select 组 [groupName] 的 proxies 节点名列表。
/// YAML 由 yaml_writer 渲染，组块形如：
///   - name: Mclash-AI
///     type: select
///     proxies:
///       - "US-LA-01"
///       - "DIRECT"
/// 读到下一个以 "  - name:"(同级新组)或缩进减少的行为止。
List<String> _proxiesOfGroup(String yaml, String groupName) {
  final lines = yaml.split('\n');
  var i = 0;
  // 定位到目标组的 "- name: <groupName>" 行
  while (i < lines.length) {
    final t = lines[i].trim();
    if (t == '- name: $groupName' ||
        t == '- name: "$groupName"' ||
        t == "- name: '$groupName'") {
      break;
    }
    i++;
  }
  if (i >= lines.length) {
    throw StateError('未在 YAML 中找到组 "$groupName"');
  }
  // 在该组块内找 proxies:，随后收集其下的列表项，直到遇到下一个组或非更深缩进。
  i++;
  while (i < lines.length) {
    final t = lines[i].trim();
    if (t == 'proxies:') break;
    // 兼容 flow 风格：proxies: ["US-LA-01", "DIRECT"]
    if (t.startsWith('proxies:') && t.contains('[')) {
      final inner = t.substring(t.indexOf('[') + 1, t.lastIndexOf(']'));
      return inner
          .split(',')
          .map((e) => e.trim().replaceAll('"', '').replaceAll("'", ''))
          .where((e) => e.isNotEmpty)
          .toList();
    }
    // 碰到下一个组的 "- name:" 说明本组没有 proxies
    if (t.startsWith('- name:')) {
      throw StateError('组 "$groupName" 没有 proxies 字段');
    }
    i++;
  }
  i++; // 跳过 "proxies:" 行
  final result = <String>[];
  while (i < lines.length) {
    final raw = lines[i];
    final t = raw.trim();
    if (t.isEmpty) {
      i++;
      continue;
    }
    // proxies 列表项缩进比 "- name" 更深；遇到顶层组项或字段则停止。
    if (!raw.startsWith('  ') || t.startsWith('- name:')) break;
    if (!t.startsWith('- ')) break;
    var v = t.substring(2).trim();
    if ((v.startsWith('"') && v.endsWith('"')) ||
        (v.startsWith("'") && v.endsWith("'"))) {
      v = v.substring(1, v.length - 1);
    }
    result.add(v);
    i++;
  }
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('启用的 AI 专线注入 组+规则集+规则，且规则在通用规则之前', () async {
    final res = await makeRealProfileTask(
      _state(const [
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: BeginnerProxyTarget(
            groupName: 'US',
            proxyName: 'US-LA-01',
          ),
          extraDomains: ['poe.com'],
        ),
      ]),
    );
    final yaml = res.a;
    // 注入了 fallback 护航组 + rule-provider + 绑定节点 + 独立专口
    expect(yaml, contains('Mclash-AI-Ingress'));
    expect(yaml, contains('mclash-AI'));
    expect(yaml, contains('US-LA-01'));
    // 用了官方聚合规则集
    expect(yaml, contains('category-ai-!cn.mrs'));
    // 自定义域名被注入
    expect(yaml, contains('poe.com'));
    // 专线规则必须在通用规则(GEOIP,CN)之前
    final aiIdx = yaml.indexOf('RULE-SET,mclash-AI-aicn,Mclash-AI-Ingress');
    final cnIdx = yaml.indexOf('GEOIP,CN');
    expect(aiIdx, greaterThan(-1));
    expect(cnIdx, greaterThan(-1));
    expect(aiIdx, lessThan(cnIdx));
  });

  test('未启用的专线不注入任何东西；无节点非AI专线跳过，而AI专线触发Fail-Closed熔断保护', () async {
    final disabled = await makeRealProfileTask(
      _state(const [
        ProxyLane(
          scene: LaneScene.ai,
          enable: false,
          target: BeginnerProxyTarget(groupName: 'US', proxyName: 'US-LA-01'),
        ),
      ]),
    );
    expect(disabled.a, isNot(contains('Mclash-AI-Ingress')));

    final noTargetStreaming = await makeRealProfileTask(
      _state(const [ProxyLane(scene: LaneScene.streaming, enable: true)]),
    );
    expect(noTargetStreaming.a, isNot(contains('Mclash-Streaming')));

    final noTargetAi = await makeRealProfileTask(
      _state(const [ProxyLane(scene: LaneScene.ai, enable: true)]),
    );
    expect(noTargetAi.a, contains('Mclash-AI-Ingress'));
    expect(_proxiesOfGroup(noTargetAi.a, 'Mclash-AI-Ingress'), ['REJECT']);
  });

  test('toDirect 场景(直连)：规则指向 DIRECT、不建组、无需节点', () async {
    final res = await makeRealProfileTask(
      _state(const [ProxyLane(scene: LaneScene.direct, enable: true)]),
    );
    final yaml = res.a;
    // rule-provider 用了 cn 规则集
    expect(yaml, contains('mclash-Direct'));
    expect(yaml, contains('cn.mrs'));
    // 规则直接指向 DIRECT
    expect(yaml, contains('RULE-SET,mclash-Direct-cn,DIRECT'));
    // 不建 select 组（组名 Mclash-Direct 大写 M 不应出现）
    expect(yaml, isNot(contains('Mclash-Direct')));
  });

  test('注入不会覆盖订阅自带的 proxy-groups', () async {
    final res = await makeRealProfileTask(
      _state(const [
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: BeginnerProxyTarget(groupName: 'US', proxyName: 'US-LA-01'),
        ),
      ]),
    );
    // 原有 PROXY 组仍在，专线组是追加而非覆盖
    expect(res.a, contains('PROXY'));
    expect(res.a, contains('Mclash-AI-Ingress'));
  });

  test('AI 护航失效节点名(不在 proxies/groups)：严格 Fail-Closed 熔断为 [REJECT]，绝不漏 DIRECT', () async {
    // proxies 置空 → 绑定的 US-LA-01 不在当前配置(模拟换订阅/节点下线)
    final res = await makeRealProfileTask(
      _state(
        const [
          ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: 'US',
              proxyName: 'US-LA-01',
            ),
          ),
        ],
        proxies: const [],
      ),
    );
    final yaml = res.a;
    // 组仍被注入(规则仍指向它)，但 proxies 严格熔断为 REJECT，绝不含失效名或 DIRECT
    final proxies = _proxiesOfGroup(yaml, 'Mclash-AI-Ingress');
    expect(proxies, equals(['REJECT']));
    expect(proxies, isNot(contains('DIRECT')));
    expect(proxies, isNot(contains('US-LA-01')));
  });

  test('AI 护航有效节点名(确在 proxies 里)：锁定该节点并以 REJECT 兜底，绝不带 DIRECT', () async {
    final res = await makeRealProfileTask(
      _state(const [
        ProxyLane(
          scene: LaneScene.ai,
          enable: true,
          target: BeginnerProxyTarget(groupName: 'US', proxyName: 'US-LA-01'),
        ),
      ]),
    );
    final proxies = _proxiesOfGroup(res.a, 'Mclash-AI-Ingress');
    expect(proxies, equals(['US-LA-01', 'REJECT']));
  });

  test('多 lane 混合(AI 有效防漏 + 流媒体失效降级直连)：各自行为正确、互不影响、底座组不被覆盖', () async {
    // 仅提供 US-LA-01；HK-02 失效
    final res = await makeRealProfileTask(
      _state(
        const [
          ProxyLane(
            scene: LaneScene.ai,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: 'US',
              proxyName: 'US-LA-01',
            ),
          ),
          ProxyLane(
            scene: LaneScene.streaming,
            enable: true,
            target: BeginnerProxyTarget(
              groupName: 'HK',
              proxyName: 'HK-02',
            ),
          ),
        ],
        proxies: const [
          {'name': 'US-LA-01', 'type': 'ss', 'server': '1.2.3.4', 'port': 443},
        ],
      ),
    );
    final yaml = res.a;
    // 有效 AI 护航：含绑定节点 + REJECT 兜底
    expect(
      _proxiesOfGroup(yaml, 'Mclash-AI-Ingress'),
      equals(['US-LA-01', 'REJECT']),
    );
    // 失效 lane：降级直连，不含失效名
    final streamingProxies = _proxiesOfGroup(yaml, 'Mclash-Streaming');
    expect(streamingProxies, equals(['DIRECT']));
    expect(streamingProxies, isNot(contains('HK-02')));
    // 底座订阅组 PROXY 不被覆盖
    expect(_proxiesOfGroup(yaml, 'PROXY'), equals(['DIRECT']));
  });

  group('macOS TUN dns-mode & auto-detect-interface synthesis', () {
    test('injects dns-mode native and auto-detect-interface without mutating input map', () async {
      final rawTun = <String, dynamic>{'enable': false};
      final res = await makeRealProfileTask(
        _state(const [], tun: rawTun, defaultTunDnsMode: 'native'),
      );
      expect(rawTun.containsKey('dns-mode'), isFalse);
      expect(res.a, contains('auto-detect-interface: true'));
      expect(res.a, contains('dns-mode: "native"'));
    });

    test('preserves explicit profile dns-mode when native default is set, but forces disabled when turned off', () async {
      final explicitHijack = await makeRealProfileTask(
        _state(
          const [],
          tun: {'dns-mode': 'hijack'},
          defaultTunDnsMode: 'native',
        ),
      );
      expect(explicitHijack.a, contains('dns-mode: "hijack"'));
      expect(explicitHijack.a, isNot(contains('dns-mode: "native"')));

      final forcedDisabled = await makeRealProfileTask(
        _state(
          const [],
          tun: {'dns-mode': 'hijack'},
          defaultTunDnsMode: 'disabled',
        ),
      );
      expect(forcedDisabled.a, contains('dns-mode: "disabled"'));
    });
  });
}
