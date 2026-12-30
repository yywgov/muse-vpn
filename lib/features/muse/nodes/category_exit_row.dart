// 穿云 1.42.0 - 节点页「按类别选出口」：一行概要，点开弹层里四类（AI / 流媒体 / 游戏 / 国内）各自点选
// 跟随规则 / 地区（国内另有直连）。选地区时在该地区节点里挑延迟最低的并记住；不测速、不加定时器。
// 逻辑见 logic/category_exit.dart。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/category_exit.dart';
import 'package:hiddify/features/muse/nodes/auto_region_chip.dart';
import 'package:hiddify/features/muse/widget/muse_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const museCategoryExitNote = '选地区后，穿云在该地区挑延迟最低的节点并固定使用；那个节点失效或想换时点这一类重挑。'
    '某一类选了地区，它的网站和应用不管规则、全局模式都走所选出口；你在「指定节点」里手动设的网站优先。';

class MuseCategoryExitRow extends ConsumerWidget {
  const MuseCategoryExitRow({super.key, required this.candidates});

  final List<MuseExitCandidate> candidates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = museParseCategoryExits(ref.watch(MusePrefs.categoryExits));
    final mt = MuseTheme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('category_exit_row'),
        icon: Icon(Icons.alt_route_outlined, size: MuseIconSize.small, color: mt.text2),
        label: Text('按类别选出口：${museCategorySummary(choices, regionLabel: museAutoRegionLabel)}', style: MuseType.caption(context).copyWith(color: mt.text2)),
        onPressed: () => museShowCategoryExits(context, candidates),
      ),
    );
  }
}

/// 打开「按类别选出口」弹层（节点页那一行、飞行仪表台的「⋯」菜单共用）。
Future<void> museShowCategoryExits(BuildContext context, List<MuseExitCandidate> candidates) => showMuseSnapSheet<void>(
  context,
  title: '按类别选出口',
  builder: (ctx, controller) => MuseCategoryExitSheet(candidates: candidates, controller: controller),
);

class MuseCategoryExitSheet extends ConsumerWidget {
  const MuseCategoryExitSheet({super.key, required this.candidates, this.controller});

  final List<MuseExitCandidate> candidates;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = museParseCategoryExits(ref.watch(MusePrefs.categoryExits));
    final names = {for (final c in candidates) c.tag: c.name};
    final mt = MuseTheme.of(context);
    return ListView(
      controller: controller,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(MuseSpace.s16, 0, MuseSpace.s16, MuseSpace.s8),
          child: Text(museCategoryExitNote, style: MuseType.caption(context).copyWith(color: mt.text2)),
        ),
        for (final c in MuseTrafficCategory.values)
          ListTile(
            key: ValueKey('category_exit_${c.key}'),
            title: Text(c.label),
            subtitle: Text(
              '${museCategoryChoiceLabel(choices[c] ?? const MuseCategoryChoice(), regionLabel: museAutoRegionLabel, nameOf: (t) => names[t])}\n${c.hint}',
            ),
            isThreeLine: true,
            trailing: const Icon(Icons.chevron_right_outlined),
            onTap: () => _pick(context, ref, c, choices),
          ),
      ],
    );
  }

  Widget _option(BuildContext ctx, {required String key, required String value, required String current, required String title, String? subtitle}) {
    final on = value == current;
    return ListTile(
      key: ValueKey(key),
      selected: on,
      leading: Icon(on ? Icons.radio_button_checked_outlined : Icons.radio_button_unchecked_outlined),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      onTap: () => Navigator.pop(ctx, value),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref, MuseTrafficCategory c, Map<MuseTrafficCategory, MuseCategoryChoice> choices) async {
    final current = choices[c] ?? const MuseCategoryChoice();
    final regions = museAutoRegionChoices([for (final n in candidates) n.region]);
    final picked = await showMuseSnapSheet<String>(
      context,
      title: '${c.label} 走哪里',
      builder: (ctx, controller) => ListView(
        controller: controller,
        children: [
          _option(ctx, key: 'category_exit_${c.key}_follow', value: '', current: current.region, title: '跟随规则（默认）', subtitle: '和现在一样，按分流规则和当前节点走'),
          if (c.allowsDirect) _option(ctx, key: 'category_exit_${c.key}_direct', value: museCategoryDirect, current: current.region, title: '直连'),
          for (final (code, n) in regions)
            _option(
              ctx,
              key: 'category_exit_${c.key}_$code',
              value: code,
              current: current.region,
              title: '${museAutoRegionLabel(code)} · $n 个节点',
              // 已选的地区再点一次 = 重挑（节点失效或想换时）
              subtitle: code == current.region ? '再点一次重挑' : null,
            ),
          if (regions.isEmpty)
            Padding(
              padding: const EdgeInsets.all(MuseSpace.s16),
              child: Text('还没有认得出地区的节点；连接并更新订阅后再来选。', style: MuseType.caption(ctx)),
            ),
        ],
      ),
    );
    if (picked == null) return;
    final next = museChooseCategoryExit(candidates, picked);
    if (picked.isNotEmpty && picked != museCategoryDirect && next.follows) return;
    final all = {...choices, c: next};
    await ref.read(MusePrefs.categoryExits.notifier).update(museCategoryExitsToRaw(all));
  }
}
