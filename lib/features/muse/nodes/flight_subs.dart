// 穿云 1.39.0 主题「飞行仪表台」的订阅弹层（按 1.39 效果图）：标题「订阅 N 个」+ 圆形「全部更新」「更多」+ 墨色「添加」；
// 正在用的订阅一张大卡（名称 · 正在使用 · 剩余、到期胶囊、剩余流量大数 / 总量、24 格流量块、已用 · 更新时间、立即更新）；
// 「其他订阅」是两行条目（到期 · 更新时间 / 名字 ······ 剩余 + 状态 + ⋮）。
// 操作与经典弹层完全相同（全部更新、排序、订阅设置、全部订阅修改、添加、立即更新 / 重试、切换订阅、每行 ⋮ 的全部操作）。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/features/muse/widget/muse_floor_fit.dart';
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/features/muse/config/muse_config_page.dart' show showMuseProfileOrder;
import 'package:hiddify/features/muse/config/rules_page.dart' show museOpenRules, MuseRulesTab;
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/secure_store.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart' show MusePopupMenuButton;
import 'package:hiddify/features/muse/home/clipboard_import.dart';
import 'package:hiddify/features/muse/logic/node_order.dart';
import 'package:hiddify/features/muse/logic/profile_tools.dart';
import 'package:hiddify/features/muse/logic/subs_view.dart';
import 'package:hiddify/features/muse/logic/subscription_bar.dart';
import 'package:hiddify/features/muse/nodes/subs_sheet.dart' show museExpiryMeta;
import 'package:hiddify/features/muse/settings/more_settings.dart' show musePushPage, MuseSubSettingsPage, museSubSettingsTitle;
import 'package:hiddify/features/muse/widget/flight_parts.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profiles_update_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/profile/widget/profile_tile.dart' show ProfileActionsMenu;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 订阅弹层（飞行仪表台）。
class MuseFlightSubsPanel extends ConsumerWidget {
  const MuseFlightSubsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final profiles = ref.watch(profilesNotifierProvider).valueOrNull ?? const <ProfileEntity>[];
    final byId = {for (final p in profiles) p.id: p};
    final ordered = [for (final id in museOrderIds(profiles.map((e) => e.id).toList(), ref.watch(MusePrefs.profileOrder))) ?byId[id]];
    final remoteList = profiles.whereType<RemoteProfileEntity>().toList();
    final remotes = remoteList.length;
    final updatingCount = remoteList.where((p) => ref.watch(updateProfileNotifierProvider(p.id)).isLoading).length;
    final updateAll = museSubsUpdateAllState(remotes: remotes, updating: updatingCount);

    Future<void> onMore(String v) async {
      switch (v) {
        case 'order':
          await showMuseProfileOrder(context, ref, profiles);
        case 'sub_settings':
          await musePushPage(context, const MuseSubSettingsPage());
        case 'overrides':
          await museOpenRules(context, tab: MuseRulesTab.overrides);
      }
    }

    final header = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(MuseSpace.s16, 0, MuseSpace.s16, MuseSpace.s8),
      child: Row(
        children: [
          Expanded(
            // 1.40.0：「订阅 N 个」一行放不下时「N 个」换到下一行，不再省略
            child: profiles.length > 1
                ? MuseTitleWithTail(title: '订阅', titleStyle: MuseFlightType.title(f).copyWith(fontSize: MuseTextLevel.title.size), tail: '${profiles.length} 个', tailStyle: MuseFlightType.meta(f, color: f.tertiary), tailKey: const ValueKey('subs_count'))
                : Text('订阅', maxLines: 1, softWrap: false, style: MuseFlightType.title(f).copyWith(fontSize: MuseTextLevel.title.size)),
          ),
          if (remotes > 0)
            MuseFlightCircleButton(
              key: const ValueKey('subs_update_all'),
              icon: Icons.sync_outlined,
              tooltip: updateAll.tooltip,
              onPressed: updateAll.enabled ? () => ref.read(foregroundProfilesUpdateNotifierProvider.notifier).trigger() : null,
            ),
          MusePopupMenuButton<String>(
            key: const ValueKey('subs_more'),
            tooltip: '更多',
            icon: Container(
              width: MuseFlightSize.iconButton,
              height: MuseFlightSize.iconButton,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: f.hair, width: MuseSize.hairline)),
              child: Icon(Icons.more_horiz_outlined, size: MuseFlightSize.iconGlyph, color: f.ink),
            ),
            onSelected: onMore,
            itemBuilder: (_) => [
              if (profiles.length > 1) const PopupMenuItem(key: ValueKey('subs_more_order'), value: 'order', child: Text('排序')),
              const PopupMenuItem(key: ValueKey('subs_more_settings'), value: 'sub_settings', child: Text(museSubSettingsTitle)),
              if (profiles.isNotEmpty) const PopupMenuItem(key: ValueKey('subs_more_overrides'), value: 'overrides', child: Text('全部订阅修改')),
            ],
          ),
          const SizedBox(width: MuseSpace.s4),
          FilledButton.icon(
            key: const ValueKey('subs_add'),
            style: FilledButton.styleFrom(backgroundColor: f.ink, foregroundColor: f.sheet, minimumSize: const Size(0, MuseFlightSize.iconButton), shape: MuseShape.full),
            onPressed: () {
              Navigator.of(context).pop();
              ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile();
            },
            icon: const Icon(Icons.add_outlined, size: MuseIconSize.small),
            label: const Text('添加'),
          ),
        ],
      ),
    );

    final current = ordered.where((p) => p.active).firstOrNull;
    final others = [for (final p in ordered) if (p != current) p];
    return Column(
      key: const ValueKey('subs_panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const MuseClipboardOfferTile(),
        if (profiles.isEmpty)
          Padding(
            key: const ValueKey('subs_empty'),
            padding: const EdgeInsets.fromLTRB(MuseSpace.s16, MuseSpace.s8, MuseSpace.s16, MuseSpace.s24),
            child: Text('还没有订阅。点右上角「添加」，可以粘贴链接、扫码或从文件导入。', style: MuseFlightType.meta(f)),
          ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(MuseSpace.s16, 0, MuseSpace.s16, MuseSpace.s16 + MediaQuery.paddingOf(context).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (current != null) _FlightCurrentSub(key: ValueKey('subs_row_${current.id}'), profile: current),
                if (others.isNotEmpty) ...[
                  MuseFlightHeading(key: const ValueKey('subs_others_caption'), title: current == null ? '订阅' : '其他订阅', top: MuseSpace.s16),
                  for (final p in others) _FlightSubRow(key: ValueKey('subs_row_${p.id}'), profile: p),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 一个订阅的显示数据（大卡与行共用）。
class _SubFacts {
  _SubFacts(this.profile, {required this.updating, required this.failed, required DateTime now}) {
    final remote = profile is RemoteProfileEntity ? profile as RemoteProfileEntity : null;
    this.remote = remote;
    final info = remote?.subInfo;
    final bars = info == null ? const <MuseSubBar>[] : museSubscriptionBars(info, now: now);
    traffic = bars.where((b) => b.kind == 'traffic').firstOrNull;
    expiry = bars.where((b) => b.kind == 'expiry').firstOrNull;
    left = info == null ? 0 : (info.total - info.upload - info.download).clamp(0, info.total);
    total = info?.total ?? 0;
    used = info == null ? null : museSubUsedLine(upload: info.upload, download: info.download, total: info.total);
    update = remote == null ? '本地 · 不需要更新' : museSubUpdateState(updating: updating, failed: failed, lastUpdate: remote.lastUpdate, now: now);
  }

  final ProfileEntity profile;
  final bool updating;
  final bool failed;
  late final RemoteProfileEntity? remote;
  late final MuseSubBar? traffic;
  late final MuseSubBar? expiry;
  late final int left;
  late final int total;
  late final String? used;
  late final String update;

  /// 「87.6 GB / 120 GB」
  String? get leftOfTotal => traffic == null ? null : (left <= 0 ? '已用完' : museBytesOf(left, total));

  /// 到期胶囊的字与颜色
  String? get expiryText => expiry == null ? null : museExpiryMeta(expiry!.trailing);
  Color get expiryColor => expiry == null ? MuseFlight.ok : (expiry!.trailing == '已到期' ? MuseFlight.alert : (expiry!.warn ? MuseFlight.caution : MuseFlight.ok));
}

/// 选中一个订阅并关掉弹层（与经典弹层相同）。
Future<void> _pick(BuildContext context, WidgetRef ref, ProfileEntity profile) async {
  final nav = Navigator.of(context);
  if (!profile.active) {
    try {
      await ref.read(profilesNotifierProvider.notifier).selectActiveProfile(profile.id);
    } catch (_) {
      try {
        ref.read(inAppNotificationControllerProvider).showErrorToast('切换订阅失败');
      } catch (_) {}
      return;
    }
  }
  if (nav.mounted && nav.canPop()) nav.pop();
}

Widget _menu(ProfileEntity profile, MuseFlight f) => ProfileActionsMenu(
  profile,
  (context, toggle, _) => IconButton(
    key: ValueKey('subs_row_menu_${profile.id}'),
    tooltip: museZh('${profile.name} 的操作'),
    onPressed: toggle,
    icon: Icon(Icons.more_vert_outlined, size: MuseIconSize.small, color: f.tertiary),
  ),
);

/// 正在用的订阅：大卡。
class _FlightCurrentSub extends ConsumerWidget {
  const _FlightCurrentSub({super.key, required this.profile});

  final ProfileEntity profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final state = ref.watch(updateProfileNotifierProvider(profile.id));
    final updating = state.isLoading;
    final failed = !updating && state.hasError;
    final s = _SubFacts(profile, updating: updating, failed: failed, now: DateTime.now());
    final lot = s.leftOfTotal;
    final parts = lot?.split(' / ');
    final big = parts == null ? null : parts.first.split(' ');
    final warn = s.traffic?.warn ?? false;
    final remote = s.remote;
    return Material(
      key: const ValueKey('subs_current_card'),
      color: f.inset,
      shape: MuseShape.of(MuseFlightSize.statRadius, side: BorderSide(color: f.sheetHair, width: MuseSize.hairline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _pick(context, ref, profile),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(MuseSpace.s16, MuseSpace.s12, MuseSpace.s4, MuseSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // 1.40.0：窄屏大字号时到期胶囊换到下一行，名字不再被省略（一行放得下时与原来相同：胶囊靠右）
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: MuseSpace.s8,
                      runSpacing: MuseSpace.s4,
                      children: [
                        Text(
                          '${profile.name} · 正在使用${s.traffic == null ? '' : ' · 剩余'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: MuseFlightType.eyebrow(f),
                        ),
                        if (s.expiryText != null) MuseFlightPill(key: const ValueKey('subs_current_expiry'), label: s.expiryText!, fill: s.expiryColor),
                      ],
                    ),
                  ),
                  _menu(profile, f),
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: MuseSpace.s12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (big != null && parts != null) ...[
                      const SizedBox(height: MuseSpace.s8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            // 1.40.0：大数放不下时缩小，单位字最多缩到实际 14
                            child: MuseFloorFit(
                              smallest: MuseFlightSize.figureUnit,
                              reflow: false,
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(text: big.first, style: MuseFlightType.digits(MuseFlightSize.figure, MuseType.numberWeight, warn ? MuseFlight.alert : f.ink, tracking: -1)),
                                    if (big.length > 1) TextSpan(text: ' ${big.sublist(1).join(' ')}', style: MuseFlightType.digits(MuseFlightSize.figureUnit, FontWeight.w600, f.secondary)),
                                  ],
                                ),
                                key: const ValueKey('subs_current_left'),
                                maxLines: 1,
                              ),
                            ),
                          ),
                          if (parts.length > 1) Text('/ ${parts[1]}', maxLines: 1, style: MuseFlightType.meta(f)),
                        ],
                      ),
                      const SizedBox(height: MuseSpace.s12),
                      _Blocks(remaining: s.traffic!.remaining, f: f),
                    ],
                    if (remote != null && museUrlUnreadable(remote.url)) ...[
                      const SizedBox(height: MuseSpace.s8),
                      Text(museUnreadableHint, key: ValueKey('subs_url_unreadable_${profile.id}'), style: MuseFlightType.meta(f, color: MuseFlight.alert)),
                    ],
                    const SizedBox(height: MuseSpace.s12),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: MuseSpace.s8,
                      runSpacing: MuseSpace.s8,
                      children: [
                        Text(
                          [?s.used, s.update].join(' · '),
                          key: ValueKey('subs_meta_${profile.id}'),
                          style: MuseFlightType.meta(f, color: failed ? MuseFlight.alert : f.secondary),
                        ),
                        if (remote != null)
                          OutlinedButton.icon(
                            key: const ValueKey('subs_current_update'),
                            onPressed: updating ? null : () => ref.read(updateProfileNotifierProvider(profile.id).notifier).updateProfile(remote),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: f.ink,
                              minimumSize: const Size(0, MuseFlightSize.chip),
                              shape: MuseShape.full,
                              side: BorderSide(color: f.ink),
                            ),
                            icon: const Icon(Icons.sync_outlined, size: MuseIconSize.tiny),
                            label: Text(updating ? '正在更新…' : (failed ? '重试更新' : '立即更新')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 24 格流量块：已用的格子用墨色，剩下的用浅底（按剩余比例）。
class _Blocks extends StatelessWidget {
  const _Blocks({required this.remaining, required this.f});

  final double remaining;
  final MuseFlight f;

  @override
  Widget build(BuildContext context) {
    final usedCells = ((1 - remaining) * MuseFlightSize.blocks).round().clamp(0, MuseFlightSize.blocks);
    return Semantics(
      label: museZh('已用 ${((1 - remaining) * 100).round()}%'),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = ((box.maxWidth - MuseFlightSize.blockGap * (MuseFlightSize.blocks - 1)) / MuseFlightSize.blocks).clamp(1.0, MuseFlightSize.blockW * 2);
          return Row(
            key: const ValueKey('subs_blocks'),
            children: [
              for (var i = 0; i < MuseFlightSize.blocks; i++) ...[
                if (i > 0) const SizedBox(width: MuseFlightSize.blockGap),
                Container(
                  width: w,
                  height: MuseFlightSize.blockH,
                  decoration: BoxDecoration(color: i < usedCells ? f.blockOn : f.blockOff, borderRadius: const BorderRadius.all(Radius.circular(MuseFlightSize.blockRadius))),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// 其他订阅的一行。
class _FlightSubRow extends ConsumerWidget {
  const _FlightSubRow({super.key, required this.profile});

  final ProfileEntity profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final state = ref.watch(updateProfileNotifierProvider(profile.id));
    final updating = state.isLoading;
    final failed = !updating && state.hasError;
    final s = _SubFacts(profile, updating: updating, failed: failed, now: DateTime.now());
    final label = [?s.expiryText, s.update].join(' · ');
    final lot = s.leftOfTotal;
    final Widget status = s.remote == null
        ? Text('本地配置', maxLines: 1, style: MuseFlightType.meta(f))
        : failed
        ? const MuseFlightPill(label: '更新失败', fill: MuseFlight.alert)
        : updating
        ? const MuseFlightPill(label: '更新中')
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: MuseSize.dot, height: MuseSize.dot, decoration: const BoxDecoration(color: MuseFlight.ok, shape: BoxShape.circle)),
              const SizedBox(width: MuseFlightSize.dotGap),
              Text('已更新', maxLines: 1, style: MuseFlightType.meta(f)),
            ],
          );
    return KeyedSubtree(
      key: ValueKey('subs_meta_${profile.id}'),
      child: MuseFlightRow(
        label: label,
        labelColor: failed ? MuseFlight.alert : null,
        name: profile.name,
        semantics: '切换到订阅 ${profile.name}${lot == null ? '' : '，剩 $lot'}',
        onTap: () => _pick(context, ref, profile),
        trailing: [
          if (lot != null)
            Flexible(
              // 1.40.0：最多缩到实际 14，再放不下就换行（「剩 210 GB」/「/ 300 GB」）
              child: MuseFloorFit(
                smallest: MuseFlightSize.eyebrow,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(lot == '已用完' ? lot : '剩 $lot', maxLines: 2, textAlign: TextAlign.end, style: MuseFlightType.meta(f, color: s.traffic!.warn ? MuseFlight.alert : f.secondary)),
              ),
            ),
          const SizedBox(width: MuseSpace.s8),
          status,
          _menu(profile, f),
        ],
      ),
    );
  }
}
