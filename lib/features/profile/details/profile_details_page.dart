import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/logic/sub_tools.dart';
import 'package:hiddify/features/muse/data/secure_screen.dart';
import 'package:hiddify/features/muse/widget/muse_common.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/features/profile/details/profile_details_notifier.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ProfileDetailsPage extends HookConsumerWidget with PresLogger {
  const ProfileDetailsPage({super.key, required this.id});

  final String id;

  String _genSliderText(Translations t, int sliderValue) {
    if (sliderValue == 0) {
      return t.common.auto;
    } else if (sliderValue < 24) {
      return t.common.interval.hour(n: sliderValue);
    }
    final day = t.common.interval.day(n: sliderValue ~/ 24);
    final hour = t.common.interval.hour(n: sliderValue % 24);
    return '$day $hour';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = ref.watch(translationsProvider).requireValue;
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final provider = profileDetailsNotifierProvider(id);

    return ref
        .watch(ProfileDetailsNotifierProvider(id))
        .when(
          data: (data) {
            final isLoading = data.loadingState is AsyncLoading;
            final userOverride = data.profile.userOverride ?? const UserOverride();
            final sliderFocusNode = useFocusNode(
              onKeyEvent: (node, event) {
                if (KeyboardConst.verticalArrows.contains(event.logicalKey) && event is KeyDownEvent) {
                  if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                    node.previousFocus();
                  } else {
                    node.nextFocus();
                  }
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
            );
            // 1.16.0 B8: 订阅详情 shows the subscription link: no screenshots while it is open
            return MuseSecureScope(child: MuseScaffold(
              title: t.pages.profileDetails.title,
              actions: [
                TextButton.icon(
                  onPressed: isLoading || !data.isDetailsChanged
                      ? null
                      : () async {
                          if (formKey.currentState!.validate()) {
                            await ref.read(provider.notifier).save().then((success) {
                              ref
                                  .read(inAppNotificationControllerProvider)
                                  .showSuccessToast(t.pages.profiles.msg.save.success);
                              // 1.20.2：也会从订阅弹层用根导航打开（不是 go_router 页面），用 Navigator 关闭两种都对
                              if (success && context.mounted) Navigator.of(context).pop();
                            });
                          }
                        },
                  icon: const Icon(Icons.check_outlined),
                  label: Text(t.common.save),
                ),
                const Gap(8),
              ],
              body: ListView(
                children: [
                  Form(
                    key: formKey,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16, vertical: MuseSpace.s8),
                          child: CustomTextFormField(
                            maxLines: 1,
                            initialValue: userOverride.name ?? data.profile.name,
                            validator: (value) =>
                                (value?.isEmpty ?? true) ? t.pages.profileDetails.form.emptyName : null,
                            onChanged: (value) => ref
                                .read(ProfileDetailsNotifierProvider(id).notifier)
                                .setUserOverride(userOverride.copyWith(name: value)),
                            label: t.common.name,
                            hint: t.pages.profileDetails.form.nameHint,
                          ),
                        ),
                        if (data.profile case RemoteProfileEntity(:final url))
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16, vertical: MuseSpace.s8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.common.url,
                                  style: MuseTextLevel.footnote.style(context, weight: FontWeight.w600).copyWith(color: theme.colorScheme.onSurface),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const Gap(4),
                                // 穿云 1.5.0 #187: the token stays hidden until asked for
                                MuseMaskedUrl(
                                  url: url,
                                  masked: museMaskSubUrl(url),
                                  style: MuseTextLevel.footnote.style(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        const Divider(indent: 16, endIndent: 16),
                        if (data.profile case RemoteProfileEntity(:final options)) ...[
                          SwitchListTile.adaptive(
                            title: Text(
                              t.pages.profileDetails.form.disableAutoUpdate,
                              style: theme.textTheme.titleSmall!.copyWith(color: theme.colorScheme.onSurface),
                            ),
                            value: userOverride.isAutoUpdateDisable,
                            onChanged: (value) => ref
                                .read(ProfileDetailsNotifierProvider(id).notifier)
                                .setUserOverride(userOverride.copyWith(isAutoUpdateDisable: value)),
                          ),
                          AnimatedSize(
                            alignment: Alignment.topCenter,
                            duration: museDuration(context, MuseMotion.expand),
                            curve: MuseMotion.curve,
                            child: !userOverride.isAutoUpdateDisable
                                ? Column(
                                    children: [
                                      const Divider(indent: 16, endIndent: 16),
                                      const Gap(12),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                t.pages.profileDetails.form.autoUpdateInterval,
                                                style: theme.textTheme.titleSmall!.copyWith(
                                                  color: theme.colorScheme.onSurface,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              _genSliderText(t, userOverride.updateInterval ?? 0),
                                              style: MuseTextLevel.footnote.style(context).copyWith(
                                                color: theme.colorScheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Gap(4),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s12),
                                        child: Slider(
                                          focusNode: sliderFocusNode,
                                          value:
                                              userOverride.updateInterval?.toDouble() ??
                                              options?.updateInterval.inHours.toDouble() ??
                                              0.0,
                                          max: 96,
                                          divisions: 96,
                                          label: museZh((userOverride.updateInterval ?? 0).toString()),
                                          onChanged: (double value) => ref
                                              .read(ProfileDetailsNotifierProvider(id).notifier)
                                              .setUserOverride(userOverride.copyWith(updateInterval: value.toInt())),
                                        ),
                                      ),
                                    ],
                                  )
                                : const SizedBox.shrink(),
                          ),
                          const Divider(indent: 16, endIndent: 16),
                        ],
                        ListTile(
                          title: Text(t.pages.profileDetails.lastUpdate),
                          leading: const Icon(Icons.history_outlined),
                          subtitle: Text(data.profile.lastUpdate.format()),
                          // 1.40.0 全局去小字：dense 会把标题缩到 13、副标题 12，改用紧凑间距（字号不变）
                          visualDensity: VisualDensity.compact,
                        ),
                        if (data.profile case RemoteProfileEntity(:final subInfo?)) ...[
                          const Divider(indent: 16, endIndent: 16),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16, vertical: MuseSpace.s8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    style: MuseTextLevel.footnote.style(context, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    TextSpan(
                                      children: [
                                        _buildSubProp(
                                          Icons.upload_outlined,
                                          subInfo.upload.size(),
                                          t.components.subscriptionInfo.upload,
                                        ),
                                        const TextSpan(text: "     "),
                                        _buildSubProp(
                                          Icons.download_outlined,
                                          subInfo.download.size(),
                                          t.components.subscriptionInfo.download,
                                        ),
                                        const TextSpan(text: "     "),
                                        _buildSubProp(
                                          Icons.swap_vert_outlined,
                                          subInfo.total.size(),
                                          t.components.subscriptionInfo.total,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Gap(12),
                                  Text.rich(
                                    style: MuseTextLevel.footnote.style(context, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    TextSpan(
                                      children: [
                                        _buildSubProp(
                                          Icons.timer_off_outlined,
                                          subInfo.expire.format(),
                                          t.components.subscriptionInfo.expireDate,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ));
          },
          error: (error, stackTrace) => MuseScaffold(
            title: t.pages.profileDetails.title,
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outlined),
                  Text(t.presentShortError(error)),
                  Text(error.toString()),
                ],
              ),
            ),
          ),
          loading: () => MuseScaffold(
            title: t.pages.profileDetails.title,
            body: const Center(child: CircularProgressIndicator()),
          ),
        );
  }

  InlineSpan _buildSubProp(IconData icon, String text, String semanticLabel) {
    return TextSpan(
      children: [
        WidgetSpan(child: Icon(icon, size: MuseIconSize.tiny, semanticLabel: museZh(semanticLabel))),
        const TextSpan(text: " "),
        TextSpan(text: text),
      ],
    );
  }
}
