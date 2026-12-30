// 穿云 1.42.0 - 设置 › 分流规则 › 场景：把当前的分流模式、按类别选出口、远程 DNS、去广告、自动最快范围、
// Gemini 专用分流存成场景；点一个场景就把这些设置全部换过去（手动，提示里能撤销）。逻辑见 logic/scenes.dart。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/scenes.dart';
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/muse/nodes/auto_region_chip.dart' show museAutoRegionLabel;
import 'package:hiddify/features/muse/nodes/node_list.dart' show museAskText;
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 现在的设置，当成一个（未命名的）场景。
MuseScene museCurrentScene(WidgetRef ref, [String name = '当前']) => MuseScene(
  name: name,
  routeMode: ref.read(ConfigOptions.museRouteMode).key,
  categoryExits: ref.read(MusePrefs.categoryExits),
  remoteDns: ref.read(ConfigOptions.remoteDnsAddress),
  adBlock: ref.read(Preferences.museAdBlockLevel),
  autoRegion: ref.read(MusePrefs.autoRegion),
  geminiRoute: ref.read(MusePrefs.geminiRoute),
);

/// 把场景的设置写进偏好（只写有变化的；改动会照常热重载）。
Future<void> museApplyScene(WidgetRef ref, MuseScene s) async {
  final cur = museCurrentScene(ref);
  if (cur.routeMode != s.routeMode) await ref.read(ConfigOptions.museRouteMode.notifier).update(MuseRouteMode.fromKey(s.routeMode));
  if (cur.categoryExits != s.categoryExits) await ref.read(MusePrefs.categoryExits.notifier).update(s.categoryExits);
  if (s.remoteDns.isNotEmpty && cur.remoteDns != s.remoteDns) await ref.read(ConfigOptions.remoteDnsAddress.notifier).update(s.remoteDns);
  if (cur.adBlock != s.adBlock) await ref.read(Preferences.museAdBlockLevel.notifier).update(s.adBlock);
  if (cur.autoRegion != s.autoRegion) await ref.read(MusePrefs.autoRegion.notifier).update(s.autoRegion);
  if (cur.geminiRoute != s.geminiRoute) await ref.read(MusePrefs.geminiRoute.notifier).update(s.geminiRoute);
}

class MuseScenesPage extends ConsumerWidget {
  const MuseScenesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = museParseScenes(ref.watch(MusePrefs.scenes));
    // 跟着这几项刷新「正在用」
    ref.watch(ConfigOptions.museRouteMode);
    ref.watch(MusePrefs.categoryExits);
    ref.watch(ConfigOptions.remoteDnsAddress);
    ref.watch(Preferences.museAdBlockLevel);
    ref.watch(MusePrefs.autoRegion);
    ref.watch(MusePrefs.geminiRoute);
    final current = museCurrentScene(ref);
    final active = museActiveScene(list, current);
    final mt = MuseTheme.of(context);
    return MuseScaffold(
      title: '场景',
      body: MuseGroupedBody(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: MuseSpace.page(context), vertical: MuseSpace.s8),
            child: Text(
              '场景记下：分流模式、按类别选出口、远程 DNS、去广告、自动最快范围、Gemini 专用分流。点一个场景就全部换过去；只在你点了才切换，不会自己切。',
              style: MuseType.caption(context).copyWith(color: mt.text2),
            ),
          ),
          MuseSection(
            dividerIndent: MuseSpace.s16,
            children: [
              for (final s in list)
                MuseTile(
                  key: ValueKey('scene_${s.name}'),
                  leading: Icon(s.name == active ? Icons.radio_button_checked_outlined : Icons.radio_button_unchecked_outlined),
                  title: s.name == active ? '${s.name}（正在用）' : s.name,
                  subtitle: museSceneSummary(s, regionLabel: museAutoRegionLabel),
                  trailing: IconButton(
                    key: ValueKey('scene_more_${s.name}'),
                    tooltip: museZh('更多'),
                    icon: const Icon(Icons.more_horiz_outlined),
                    onPressed: () => _more(context, ref, list, s),
                  ),
                  onTap: () => _switch(context, ref, s),
                ),
              MuseTile(
                key: const ValueKey('scene_save_current'),
                leading: const Icon(Icons.add_outlined),
                title: '把当前设置存为场景',
                subtitle: list.isEmpty ? '例如「在家」「公司」「看剧」「打游戏」' : null,
                onTap: () => _saveCurrent(context, ref, list),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _switch(BuildContext context, WidgetRef ref, MuseScene s) async {
    final before = museCurrentScene(ref, '切换前');
    final changes = museSceneChanges(before, s, regionLabel: museAutoRegionLabel);
    final toast = ref.read(inAppNotificationControllerProvider);
    if (changes.isEmpty) {
      toast.showInfoToast('已经是「${s.name}」的设置');
      return;
    }
    await museApplyScene(ref, s);
    toast.showSuccessToast('已切换到「${s.name}」：${changes.length} 项设置已改', action: (label: '撤销', onPressed: () => museApplyScene(ref, before)));
  }

  Future<void> _saveCurrent(BuildContext context, WidgetRef ref, List<MuseScene> list) async {
    final name = (await museAskText(context, '场景名字', hint: '如：在家、公司、看剧'))?.trim();
    if (name == null || name.isEmpty) return;
    final next = museSaveScene(list, museCurrentScene(ref, name));
    final toast = ref.read(inAppNotificationControllerProvider);
    if (next == null) {
      toast.showInfoToast('最多存 $museSceneMax 个场景，先删掉一个');
      return;
    }
    await ref.read(MusePrefs.scenes.notifier).update(museScenesToRaw(next));
    toast.showSuccessToast('已存为场景「$name」');
  }

  Future<void> _more(BuildContext context, WidgetRef ref, List<MuseScene> list, MuseScene s) async {
    final act = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(key: const ValueKey('scene_overwrite'), leading: const Icon(Icons.save_outlined), title: const Text('用当前设置覆盖'), onTap: () => Navigator.pop(ctx, 'overwrite')),
            ListTile(key: const ValueKey('scene_rename'), leading: const Icon(Icons.edit_outlined), title: const Text('改名'), onTap: () => Navigator.pop(ctx, 'rename')),
            ListTile(key: const ValueKey('scene_delete'), leading: const Icon(Icons.delete_outline_outlined), title: const Text('删除'), onTap: () => Navigator.pop(ctx, 'delete')),
          ],
        ),
      ),
    );
    if (act == null || !context.mounted) return;
    final n = ref.read(MusePrefs.scenes.notifier);
    switch (act) {
      case 'overwrite':
        await n.update(museScenesToRaw(museSaveScene(list, museCurrentScene(ref, s.name))!));
      case 'rename':
        final name = (await museAskText(context, '新名字', initial: s.name))?.trim();
        if (name == null || name.isEmpty || name == s.name || list.any((x) => x.name == name)) return;
        await n.update(museScenesToRaw([for (final x in list) x.name == s.name ? x.renamed(name) : x]));
      case 'delete':
        final raw = ref.read(MusePrefs.scenes);
        await n.update(museScenesToRaw(museDeleteScene(list, s.name)));
        ref.read(inAppNotificationControllerProvider).showSuccessToast('已删除「${s.name}」', action: (label: '撤销', onPressed: () => n.update(raw)));
    }
  }
}
