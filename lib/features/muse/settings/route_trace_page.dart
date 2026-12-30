// 穿云 1.42.0 - 设置 › 分流规则 › 工具 › 走线追踪：输入一个网址，点一次跑一次（不自动、不轮询）。
// 显示 DNS 耗时 → 命中规则 → 策略 → 出口 → 首字节。逻辑见 logic/route_trace.dart。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/data/quick_rules_provider.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/logic/category_exit.dart';
import 'package:hiddify/features/muse/logic/quick_rules.dart';
import 'package:hiddify/features/muse/logic/route_trace.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart' show museNodeName;
import 'package:hiddify/features/muse/settings/more_settings.dart' show museEffectiveRules;
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class MuseRouteTracePage extends HookConsumerWidget {
  const MuseRouteTracePage({super.key, this.probe});

  /// 测试用：替换网络测量
  final Future<List<MuseTraceStep>> Function(String host, {int? proxyPort, bool blocked})? probe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final steps = useState<List<MuseTraceStep>>(const []);
    final running = useState(false);
    final error = useState<String?>(null);
    final mt = MuseTheme.of(context);

    Future<void> run() async {
      if (running.value) return;
      final host = museTraceHost(controller.text);
      if (host == null) {
        error.value = '请输入一个网址或域名，如 chatgpt.com';
        steps.value = const [];
        return;
      }
      error.value = null;
      running.value = true;
      final group = ref.read(museNodeGroupProvider).valueOrNull;
      final names = {for (final e in group?.items ?? const <OutboundInfo>[]) e.tag: museNodeName(e)};
      final connected = ref.read(connectionNotifierProvider).valueOrNull is Connected;
      final route = museTraceRoute(
        host: host,
        userNodeRules: museMergeNodeRules(museParseNodeRules(ref.read(MusePrefs.nodeRules)), ref.read(museTempNodeRulesProvider)),
        categories: museParseCategoryExits(ref.read(MusePrefs.categoryExits)),
        rules: museEffectiveRules(ref),
        currentNode: connected && group != null ? (names[group.selected] ?? group.selected) : '',
        nameOf: (t) => names[t],
      );
      steps.value = [MuseTraceStep('域名', host), ...route, const MuseTraceStep('DNS 解析', '测量中…'), const MuseTraceStep('首字节', '测量中…')];
      final blocked = route.any((s) => s.label == '策略' && !s.ok);
      final port = connected ? museEffectiveMixedPort(ref.read) : null;
      final measured = await (probe ?? (h, {proxyPort, blocked = false}) => museTraceProbe(h, proxyPort: proxyPort, blocked: blocked))(host, proxyPort: port, blocked: blocked);
      if (!context.mounted) return;
      steps.value = [MuseTraceStep('域名', host), measured.first, ...route, ...measured.skip(1)];
      running.value = false;
    }

    return MuseScaffold(
      title: '走线追踪',
      body: MuseGroupedBody(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: MuseSpace.page(context), vertical: MuseSpace.s8),
            child: TextField(
              key: const ValueKey('route_trace_field'),
              controller: controller,
              keyboardType: TextInputType.url,
              onSubmitted: (_) => run(),
              decoration: InputDecoration(
                hintText: museZh('输入一个网址，如 chatgpt.com'),
                filled: true,
                fillColor: mt.card,
                border: const OutlineInputBorder(borderRadius: MuseRadius.cardAll, borderSide: BorderSide.none),
                suffixIcon: IconButton(key: const ValueKey('route_trace_go'), tooltip: museZh('追踪'), icon: const Icon(Icons.search_outlined), onPressed: run),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: MuseSpace.page(context)),
            child: Text(
              error.value ?? '点一次测一次：DNS 解析在本机做（连接后经穿云），首字节经穿云取一次网站应答头；走节点时网站实际由节点那边解析。',
              style: MuseType.caption(context).copyWith(color: error.value == null ? mt.text2 : Theme.of(context).colorScheme.error),
            ),
          ),
          if (steps.value.isNotEmpty)
            MuseSection(
              dividerIndent: MuseSpace.s16,
              children: [
                for (final (i, s) in steps.value.indexed)
                  MuseTile(
                    key: ValueKey('route_trace_step_$i'),
                    leading: Icon(s.ok ? Icons.check_circle_outlined : Icons.error_outline_outlined, color: s.ok ? mt.text2 : Theme.of(context).colorScheme.error),
                    title: s.label,
                    subtitle: s.value,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
