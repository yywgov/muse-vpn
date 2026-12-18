import 'package:hiddify/features/muse/data/secure_store.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_motion_widgets.dart';
import 'package:hiddify/features/muse/config/sub_override_page.dart' show MuseSubOverridePage;
import 'package:hiddify/features/profile/details/profile_details_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';
import 'package:hiddify/features/muse/settings/sub_filter_dialog.dart';
import 'package:hiddify/features/muse/settings/sub_headers_dialog.dart';
import 'package:hiddify/features/muse/logic/sub_tools.dart';
import 'package:hiddify/features/muse/widget/qr_view.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/config/runtime_config_sheet.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/features/muse/logic/node_order.dart';
import 'package:hiddify/features/muse/logic/subscription_bar.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';
import 'package:flutter/rendering.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/core/widget/adaptive_menu.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/gen/fonts.gen.dart';
import 'package:hiddify/utils/uri_utils.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ProfileTile extends HookConsumerWidget {
  const ProfileTile({super.key, required this.profile, this.margin = EdgeInsets.zero});

  final ProfileEntity profile;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);

    final selectActiveMutation = useMutation(
      initialOnFailure: (err) {
        CustomToast.error(t.presentShortError(err)).show(context);
      },
      initialOnSuccess: () {
        if (context.mounted && context.canPop()) context.pop();
      },
    );

    final subInfo = switch (profile) {
      RemoteProfileEntity(:final subInfo) => subInfo,
      _ => null,
    };


    void handleTap() {
      if (selectActiveMutation.state.isInProgress) return;
      selectActiveMutation.setFuture(ref.read(profilesNotifierProvider.notifier).selectActiveProfile(profile.id));
      if (context.canPop()) {
        context.pop();
      } else {
        context.goNamed('home');
      }
    }

    // 1.6.1: a Material 3 filled card (no shadow, no outline): the active subscription on the
    // secondary container, the others on the highest surface container; the menu sits in a
    // tonal square on the left.
    final scheme = theme.colorScheme;
    final active = profile.active;
    final card = Card(
      key: const ValueKey('profile_tile_card'),
      margin: EdgeInsets.zero,
      // 1.35.1：未选中的订阅卡用卡片色（与其他二级页卡片一致），外面一层凸起阴影
      color: active ? scheme.secondaryContainer : MuseTheme.of(context).card,
      surfaceTintColor: MusePalette.transparent,
      shadowColor: MusePalette.transparent,
      shape: MuseShape.md,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      child: IntrinsicHeight(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: MuseSize.rowMin),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: MuseSpace.s8, top: MuseSpace.s8, bottom: MuseSpace.s8),
                child: SizedBox(
                  width: MuseSize.button - MuseSpace.s8,
                  child: Material(
                    key: const ValueKey('profile_tile_leading'),
                    color: active ? scheme.primaryContainer : scheme.surfaceContainerLow,
                    shape: MuseShape.sm,
                    clipBehavior: Clip.antiAlias,
                    child: IconTheme.merge(
                      data: IconThemeData(color: active ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
                      child: Semantics(sortKey: const OrdinalSortKey(1), child: ProfileActionButton(profile, true)),
                    ),
                  ),
                ),
              ),
              Expanded(child: _body(context, t, theme, subInfo, handleTap)),
            ],
          ),
        ),
      ),
    );

    return Padding(
      padding: margin,
      child: DecoratedBox(
        key: const ValueKey('profile_tile_relief'),
        decoration: ShapeDecoration(shape: MuseShape.md, shadows: MuseRelief.raised(theme.brightness == Brightness.dark)),
        child: card,
      ),
    );
  }

  /// The tappable content: the profile name followed by the subscription info.
  Widget _body(
    BuildContext context,
    Translations t,
    ThemeData theme,
    SubscriptionInfo? subInfo,
    VoidCallback onTap,
  ) {
    return Semantics(
      button: true,
      child: InkWell(
        borderRadius: ProfileTileConst.endBorderRadius(Directionality.of(context)),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s12, vertical: MuseSpace.s4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _title(t, theme),
              // 穿云 1.2: remaining traffic / time as a thin bar, red when low or expiring.
              // 1.11.0: one bar each for 流量 and 到期, with a small label and what is left
              if (subInfo != null)
                if (museSubscriptionBars(subInfo) case final bars when bars.isNotEmpty) ...[
                  const Gap(6),
                  Column(
                    key: const ValueKey('subscription_bar'),
                    children: [
                      for (final bar in bars)
                        Padding(
                          padding: const EdgeInsets.only(bottom: MuseSpace.s4),
                          child: Row(
                            key: ValueKey('subscription_bar_${bar.kind}'),
                            children: [
                              Text(bar.label, style: MuseType.caption(context)),
                              const SizedBox(width: MuseSpace.s8),
                              Expanded(
                                child: LinearProgressIndicator(
                                  value: bar.remaining,
                                  minHeight: MuseSpace.s4,
                                  borderRadius: MuseRadius.smallAll,
                                  color: bar.warn ? theme.colorScheme.error : theme.colorScheme.primary,
                                  backgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.08),
                                ),
                              ),
                              const SizedBox(width: MuseSpace.s8),
                              Text(
                                bar.trailing,
                                style: MuseType.caption(context).copyWith(color: bar.warn ? theme.colorScheme.error : null),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              // 穿云 1.2.5: 「已用 12.3 GB / 100 GB · 剩 23 天 · 3 小时前更新」 (Clash Verge Rev's card)
              if (profile is RemoteProfileEntity)
                Text(
                  subInfo != null
                      ? museSubscriptionSummary(
                          upload: subInfo.upload,
                          download: subInfo.download,
                          total: subInfo.total,
                          expire: subInfo.expire,
                          lastUpdate: profile.lastUpdate,
                          now: DateTime.now(),
                        )
                      : museUpdatedAgo(profile.lastUpdate, now: DateTime.now()),
                  key: const ValueKey('subscription_summary'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  // 1.35.1：中文说明字不低于 14（MuseTextLevel.footnote），色取主题次级文字
                  style: MuseTextLevel.footnote.style(context, color: MuseTheme.of(context).text2).copyWith(
                    fontFeatures: MuseType.tabular,
                  ),
                ),
              if (profile is RemoteProfileEntity) const Gap(2),
            ],
          ),
        ),
      ),
    );
  }

  Widget _title(Translations t, ThemeData theme) {
    return Text(
      profile.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleMedium?.copyWith(fontFamily: PlatformUtils.isWindows ? FontFamily.emoji : null),
      semanticsLabel: profile.active
          ? t.pages.profiles.activeProfileName(name: profile.name)
          : t.pages.profiles.nonActiveProfileName(name: profile.name),
    );
  }
}

class ProfileActionButton extends HookConsumerWidget {
  const ProfileActionButton(this.profile, this.showAllActions, {super.key, this.squareBottom = false});

  final ProfileEntity profile;
  final bool showAllActions;

  /// Zeroes this button's bottom corner, matching the card when a link chip
  /// is attached flush below it.
  final bool squareBottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final update = ref.watch(updateProfileNotifierProvider(profile.id));
    final isUpdating = update.isLoading;
    // Success/failure flash is derived straight from the provider state, which
    // UpdateProfileNotifier holds for 2s then resets. It lives in the provider
    // (not widget state), so it survives the list re-sorting after an update.
    final bool? outcome = isUpdating
        ? null
        : update.hasError
        ? false
        : (update.value != null ? true : null);

    return AnimatedSwitcher(
      duration: museDuration(context, MuseMotion.expand),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0, 0.6, curve: MuseMotion.curve),
          reverseCurve: MuseMotion.exitCurve,
        ),
        child: ScaleTransition(
          scale: CurvedAnimation(parent: animation, curve: MuseMotion.curve, reverseCurve: MuseMotion.exitCurve),
          child: child,
        ),
      ),
      // Expand children so the interactive leading keeps its full tap target.
      layoutBuilder: (currentChild, previousChildren) => Stack(
        fit: StackFit.expand,
        alignment: Alignment.center,
        children: [...previousChildren, if (currentChild != null) currentChild],
      ),
      child: _leading(context, ref, t, isUpdating, outcome),
    );
  }

  /// The current leading content. Each state carries a distinct key so the
  /// [AnimatedSwitcher] cross-fades between them.
  Widget _leading(BuildContext context, WidgetRef ref, Translations t, bool isUpdating, bool? outcome) {
    if (profile case RemoteProfileEntity()) {
      // While updating, the leading is a spinning indicator; its action is blocked.
      if (isUpdating) {
        return Semantics(
          key: const ValueKey('updating'),
          label: museZh(t.pages.profiles.update),
          liveRegion: true,
          child: Tooltip(message: museZh(t.pages.profiles.update), child: const _UpdatingIndicator()),
        );
      }

      // Transient success/failure feedback shown for 2s right after the spinner.
      if (outcome case final success?) {
        return Semantics(
          key: ValueKey(success),
          label: museZh(success ? t.pages.profiles.msg.update.success : t.pages.profiles.msg.update.failure),
          liveRegion: true,
          child: Icon(
            success ? Icons.check_circle_outlined : Icons.error_outlined,
            color: success ? MusePalette.green : Theme.of(context).colorScheme.error,
          ),
        );
      }

      if (!showAllActions) {
        return Semantics(
          key: const ValueKey('update'),
          button: true,
          child: Tooltip(
            message: museZh(t.pages.profiles.update),
            child: InkWell(
              borderRadius: ProfileTileConst.startBorderRadius(Directionality.of(context), squareBottom: squareBottom),
              onTap: () => ref
                  .read(updateProfileNotifierProvider(profile.id).notifier)
                  .updateProfile(profile as RemoteProfileEntity),
              child: const Icon(Icons.sync_outlined),
            ),
          ),
        );
      }
    }
    return ProfileActionsMenu(profile, (context, toggleVisibility, _) {
      return Semantics(
        button: true,
        child: Tooltip(
          message: museZh(MaterialLocalizations.of(context).showMenuTooltip),
          child: InkWell(
            borderRadius: ProfileTileConst.startBorderRadius(Directionality.of(context), squareBottom: squareBottom),
            onTap: toggleVisibility,
            child: const Icon(Icons.more_vert_outlined),
          ),
        ),
      );
    }, key: const ValueKey('menu'));
  }
}

/// 1.18.0 P6: was a 1 s spinning icon that ignored 「移除动画」. Now a still sync icon in the
/// accent; on 标准 a light band sweeps across it while updating (stops after a timeout, and with
/// the page off screen).
class _UpdatingIndicator extends StatelessWidget {
  const _UpdatingIndicator();

  static const timeout = Duration(seconds: 60);

  @override
  Widget build(BuildContext context) {
    return MuseSweep(
      key: const ValueKey('profile_updating_sweep'),
      timeout: timeout,
      child: Icon(Icons.sync_outlined, color: Theme.of(context).colorScheme.primary),
    );
  }
}

class ProfileActionsMenu extends HookConsumerWidget {
  const ProfileActionsMenu(this.profile, this.builder, {super.key, this.child});

  final ProfileEntity profile;
  final AdaptiveMenuBuilder builder;
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;

    final menuItems = [
      if (profile case RemoteProfileEntity())
        AdaptiveMenuItem(
          title: t.common.update,
          leadingIcon: const Icon(Icons.sync_outlined),
          onTap: () {
            if (ref.read(updateProfileNotifierProvider(profile.id)).isLoading) {
              return;
            }
            ref.read(updateProfileNotifierProvider(profile.id).notifier).updateProfile(profile as RemoteProfileEntity);
          },
        ),
      // 1.4.0: QR code of the subscription (scanned by another phone, opens 穿云 to import)
      if (profile case final RemoteProfileEntity remote)
        AdaptiveMenuItem(
          leadingIcon: const Icon(Icons.qr_code_2_outlined),
          title: '二维码分享',
          onTap: () => museUrlUnreadable(remote.url)
              ? _museUnreadableToast(ref)
              : showMuseQrDialog(
            context,
            title: remote.name,
            data: museSubscriptionQrPayload(remote.url, name: remote.name),
            copyText: remote.url,
            warning: museQrSubscriptionWarning,
          ),
        ),
      // 1.6.0 C6: copy the link (it carries the subscription's key: asked first)
      if (profile case final RemoteProfileEntity remote)
        AdaptiveMenuItem(
          leadingIcon: const Icon(Icons.link_outlined),
          title: '复制链接',
          onTap: () async {
            if (museUrlUnreadable(remote.url)) return _museUnreadableToast(ref);
            final ok = await ref
                .read(dialogNotifierProvider.notifier)
                .showConfirmation(
                  title: '复制订阅链接',
                  message: '链接里带有订阅密钥，别人拿到就能用你的流量。确定要复制吗？',
                  positiveBtnTxt: '复制',
                );
            if (!ok) return;
            await Clipboard.setData(ClipboardData(text: remote.url));
            try {
              ref.read(inAppNotificationControllerProvider).showSuccessToast('已复制订阅链接');
            } catch (_) {}
          },
        ),
      // 1.14.0 R14: 订阅自定义请求头 (sent with this subscription's download only)
      if (profile case final RemoteProfileEntity remote)
        AdaptiveMenuItem(
          leadingIcon: const Icon(Icons.vpn_key_outlined),
          title: '请求头',
          onTap: () async {
            final saved = await showMuseSubHeadersDialog(context, ref, remote.id);
            if (!saved) return;
            try {
              ref.read(inAppNotificationControllerProvider).showSuccessToast('已保存请求头，下次更新订阅时生效');
            } catch (_) {}
          },
        ),
      // 1.9.0 #49: the provider's own page (renewal, plans), when the subscription named one
      if (profile case final RemoteProfileEntity remote when museRenewUrl(remote.webPageUrl, remote.supportUrl) != null)
        AdaptiveMenuItem(
          leadingIcon: const Icon(Icons.open_in_new_outlined),
          title: '打开官网 / 续费',
          onTap: () => UriUtils.tryLaunch(Uri.parse(museRenewUrl(remote.webPageUrl, remote.supportUrl)!)),
        ),
      // 1.6.0 C6: the saved config, read only and redacted
      AdaptiveMenuItem(
        leadingIcon: const Icon(Icons.data_object_outlined),
        title: '查看运行配置',
        onTap: () => showMuseRuntimeConfig(context, id: profile.id, name: profile.name),
      ),
      // 1.5.0 #43: 只显示 / 排除 for this subscription alone
      AdaptiveMenuItem(
        leadingIcon: const Icon(Icons.filter_alt_outlined),
        title: '节点筛选',
        onTap: () => museEditSubFilter(context, ref, profile.id),
      ),
      // 1.20.2：订阅覆写从 规则 › 订阅覆写 移到这里（这个订阅自己的规则 / 节点 / 分组）；压在订阅弹层上面，返回回到弹层
      AdaptiveMenuItem(
        leadingIcon: const Icon(Icons.tune_outlined),
        title: '订阅修改',
        onTap: () => museOpenSubOverride(context, profile),
      ),
      AdaptiveMenuItem(
        leadingIcon: const Icon(Icons.edit_outlined),
        title: '编辑',
        // MenuAnchor closes itself; popping here would pop the 配置 tab root and swallow the tap.
        // 1.20.2：从订阅弹层打开，页面压在弹层上面（根导航），返回键 / 预测性返回回到弹层
        onTap: () => museOpenProfileEdit(context, profile.id),
      ),
      AdaptiveMenuItem(
        leadingIcon: const Icon(Icons.delete_outlined),
        title: t.common.delete,
        onTap: () async => await ref
            .read(dialogNotifierProvider.notifier)
            .showConfirmation(
              title: t.dialogs.confirmation.profile.delete.title,
              message: t.dialogs.confirmation.profile.delete.msg,
              destructive: true,
            )
            .then((deleteConfirmed) async {
              if (!deleteConfirmed) return;
              await ref.read(profilesNotifierProvider.notifier).deleteProfile(profile);
            }),
      ),
    ];

    return AdaptiveMenu(builder: builder, items: menuItems, child: child);
  }
}

class ProfileSubscriptionInfo extends HookConsumerWidget {
  const ProfileSubscriptionInfo(this.subInfo, {super.key});

  final SubscriptionInfo subInfo;

  (String, Color?) remainingText(Translations t, ThemeData theme) {
    if (subInfo.isExpired) {
      return (t.components.subscriptionInfo.expired, theme.colorScheme.error);
    } else if (subInfo.ratio >= 1) {
      return (t.components.subscriptionInfo.noTraffic, theme.colorScheme.error);
    } else if (subInfo.remaining.inDays > 365) {
      return (t.components.subscriptionInfo.remainingUnlimited, null);
    } else {
      return (t.components.subscriptionInfo.remainingDuration(days: subInfo.remaining.inDays), null);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);

    final remaining = remainingText(t, theme);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: Flexible(
            child: Text(
              subInfo.total >
                      10 *
                          1099511627776 //10TB
                  ? "∞ GiB"
                  : subInfo.consumption.sizeOf(subInfo.total),
              semanticsLabel: t.components.subscriptionInfo.remainingTrafficSemanticLabel(
                consumed: subInfo.consumption.sizeGB(),
                total: subInfo.total.sizeGB(),
              ),
              style: MuseTextLevel.footnote.style(context, color: MuseTheme.of(context).text2),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        Flexible(
          child: Text(
            remaining.$1,
            style: MuseTextLevel.footnote.style(context, color: remaining.$2),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Used share of a subscription's traffic; colours follow the theme (primary on its container).
class RemainingTrafficIndicator extends StatelessWidget {
  const RemainingTrafficIndicator(this.ratio, {super.key});

  final double ratio;

  @override
  Widget build(BuildContext context) {
    return LinearProgressIndicator(value: ratio, borderRadius: MuseRadius.cardAll, minHeight: 6);
  }
}

/// 1.20.2：订阅的「编辑」页。订阅弹层在根导航上，编辑页也压在根导航上（弹层之上），返回键 / 预测性返回
/// 先关编辑页、回到弹层；不走 go_router 页面栈（否则会压到节点分支里、被弹层盖住）。
Future<void> museOpenProfileEdit(BuildContext context, String id) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => ProfileDetailsPage(id: id)));

/// 1.20.2：单个订阅的「订阅覆写」页（同上，压在订阅弹层之上）。
Future<void> museOpenSubOverride(BuildContext context, ProfileEntity profile) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => MuseSubOverridePage(profileId: profile.id, profileName: profile.name)));

/// 1.35.2 #2：地址解不开时，分享 / 复制改为提示重新导入（订阅不删）。
void _museUnreadableToast(WidgetRef ref) {
  try {
    ref.read(inAppNotificationControllerProvider).showErrorToast(museUnreadableHint);
  } catch (_) {}
}
