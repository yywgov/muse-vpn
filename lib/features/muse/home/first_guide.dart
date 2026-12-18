// 穿云 1.16.0 B10 - 新用户一步引导：全新安装第一次打开时弹一次「添加订阅 → 连接」，可跳过；
// 只出现一次（muse_onboarding_done），老用户升级（以前打开过穿云或已有订阅）直接记为已看过、不弹。
// 添加订阅后弹「订阅已添加」：测速并选最快 → 连接（1.35.2 第二批 #5）。不读剪贴板、不联网、无计时器。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/home/first_fastest_dialog.dart';
import 'package:hiddify/features/muse/home/home_data.dart' show museHasProfileProvider;
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/profile/add/add_profile_modal.dart' show MuseAddAction;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What to do with the guide on this start.
enum MuseFirstGuide { show, markDone, none }

/// [done]: the guide was shown (or skipped) before. [hasProfile]: subscriptions exist.
/// [changelogShown]: the version whose 更新说明 an earlier start recorded (empty on a new install).
MuseFirstGuide museFirstGuideFor({required bool done, required bool? hasProfile, required String changelogShown}) {
  if (done || hasProfile == null) return MuseFirstGuide.none;
  // an existing user (opened an older version, or already has subscriptions) never sees it
  if (hasProfile || changelogShown.isNotEmpty) return MuseFirstGuide.markDone;
  return MuseFirstGuide.show;
}

/// Set while a subscription added from the guide should be followed by 「现在连接？」 (memory only).
final museGuideAwaitConnectProvider = StateProvider<bool>((_) => false);

/// The guide's ways to add (key, icon, label, action); 扫码 only where there is a camera scanner.
List<(String, IconData, String, MuseAddAction)> museGuideActions({required bool qr}) => [
  ('guide_paste', Icons.content_paste_outlined, '粘贴订阅链接', MuseAddAction.paste),
  if (qr) ('guide_qr', Icons.qr_code_scanner_outlined, '扫码添加', MuseAddAction.qr),
];

/// Runs once on the first start: decides, records, and shows the guide when it is a new install.
/// [changelogShown] is read before this start records its version.
Future<void> museMaybeShowFirstGuide(
  BuildContext context,
  WidgetRef ref, {
  required bool? hasProfile,
  required String changelogShown,
  required bool qr,
}) async {
  final decision = museFirstGuideFor(
    done: ref.read(MusePrefs.onboardingDone),
    hasProfile: hasProfile,
    changelogShown: changelogShown,
  );
  if (decision == MuseFirstGuide.none) return;
  await ref.read(MusePrefs.onboardingDone.notifier).update(true); // only ever once
  if (decision != MuseFirstGuide.show || !context.mounted) return;
  final picked = await showMuseBottomSheet<MuseAddAction>(
    context: context,
    showDragHandle: true,
    builder: (c) => MuseFirstGuideCloser(child: MuseFirstGuideSheet(qr: qr)),
  );
  if (picked == null) return; // 跳过
  ref.read(museGuideAwaitConnectProvider.notifier).state = true;
  await ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(action: picked);
}

/// After a subscription was added from the guide (or the 首页 empty state): 1.35.2 第二批 #5 ——
/// 「订阅已添加」直接给「测速并选最快」，测完「连接」（导入 → 测速选最快 → 连接，三次点按）。
Future<void> museGuideAskConnect(BuildContext context, WidgetRef ref) async {
  ref.read(museGuideAwaitConnectProvider.notifier).state = false;
  await museShowFastestDialog(context);
}

/// Closes the guide by itself (as 跳过) once a subscription exists that was added some other way
/// while it was open — a chuanyun:// / share import, the 订阅 page, a restored backup — so it never
/// stays over a 首页 that already has one (e2e #20). Reacts to the profile count only; no timer.
class MuseFirstGuideCloser extends ConsumerWidget {
  const MuseFirstGuideCloser({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<bool?>(museHasProfileProvider, (prev, next) {
      if (next == true && context.mounted) Navigator.of(context).maybePop();
    });
    return child;
  }
}

class MuseFirstGuideSheet extends StatelessWidget {
  const MuseFirstGuideSheet({super.key, required this.qr});

  final bool qr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // scrolls on a small screen with large text (320 px at 2×)
    return SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey('first_guide_sheet'),
        padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('欢迎使用穿云', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              '一步开始：添加你的订阅，然后点「连接」',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            for (final (key, icon, label, action) in museGuideActions(qr: qr)) ...[
              SizedBox(
                height: 48,
                child: action == MuseAddAction.paste
                    ? FilledButton.icon(
                        key: ValueKey(key),
                        onPressed: () => Navigator.of(context).pop(action),
                        icon: Icon(icon),
                        label: Text(label),
                      )
                    : OutlinedButton.icon(
                        key: ValueKey(key),
                        onPressed: () => Navigator.of(context).pop(action),
                        icon: Icon(icon),
                        label: Text(label),
                      ),
              ),
              const SizedBox(height: 8),
            ],
            TextButton(
              key: const ValueKey('guide_skip'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('跳过'),
            ),
          ],
        ),
      ),
    );
  }
}
