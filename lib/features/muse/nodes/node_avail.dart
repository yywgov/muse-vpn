// 穿云 1.37.0 - 节点卡背面的「常用服务」：这个节点上次检测的 Gemini、ChatGPT、Claude、YouTube、Netflix 结果（按节点缓存），
// 和 Gemini 实测标签（「Gemini 可用 · 家宽」）。只在用户点「检测」时运行；请求经本机代理端口走当前节点，所以只有
// 正在用的节点能检测，其他节点提示先切过去。不轮询。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/home/home_data.dart' show museRunningProvider;
import 'package:hiddify/features/muse/data/gemini_service.dart';
import 'package:hiddify/features/muse/logic/gemini_pick.dart';
import 'package:hiddify/features/muse/logic/svc_avail.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 背面一行的文字：「可用」「地区不支持」…（未检测 = 「未检测」）。
String museNodeAvailText(MuseAvailResult? r) {
  if (r == null) return '未检测';
  if (r.avail == MuseAvail.ok) return r.region == null ? '可用' : '可用 · ${museAvailRegionLabel(r.region!)}';
  return r.avail.title;
}

class MuseNodeAvailSection extends ConsumerWidget {
  const MuseNodeAvailSection({super.key, required this.tag, required this.inUse, required this.ink, required this.ink2, required this.keyWidth});

  final String tag;
  final bool inUse;
  final Color ink;
  final Color ink2;
  final double keyWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(museAvailProvider);
    final saved = state.cache.of(tag);
    final label = museGeminiLabel(ref.watch(museGeminiLabelsProvider).byTag[tag]);
    final running = state.running.contains(tag);
    final connected = ref.watch(museRunningProvider);
    final small = MuseTextLevel.secondary.style(context, color: ink2);
    final value = MuseTextLevel.secondary.style(context, color: ink);
    return Column(
      key: ValueKey('node_card_avail_$tag'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(top: MuseSpace.s4),
            child: Text(label, key: const ValueKey('node_card_gemini_label'), style: value.copyWith(fontWeight: FontWeight.w600)),
          ),
        if (saved != null)
          for (final s in museAvailServices)
            if (saved.results.containsKey(s.key))
              Padding(
                padding: const EdgeInsets.only(top: MuseSpace.s4),
                child: Row(
                  children: [
                    SizedBox(width: keyWidth + MuseSpace.s32, child: Text(s.name, maxLines: 1, style: small)),
                    Expanded(child: Text(museNodeAvailText(saved.results[s.key]), maxLines: 2, style: value)),
                  ],
                ),
              ),
        Padding(
          padding: const EdgeInsets.only(top: MuseSpace.s4),
          child: inUse && connected
              ? TextButton(
                  key: ValueKey('node_card_avail_check_$tag'),
                  onPressed: running ? null : () => ref.read(museAvailProvider.notifier).check(tag),
                  child: Text(running ? '正在检测服务' : (saved == null ? '检测常用服务' : '重新检测服务')),
                )
              : Text(connected ? '切到这个节点后可检测常用服务' : '连接后可检测常用服务', key: const ValueKey('node_card_avail_hint'), style: small),
        ),
      ],
    );
  }
}
