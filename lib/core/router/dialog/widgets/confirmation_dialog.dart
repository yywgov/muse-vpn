import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ConfirmationDialog extends HookConsumerWidget {
  const ConfirmationDialog({super.key, required this.title, required this.message, this.icon, this.positiveBtnTxt, this.destructive = false});
  final String title;
  final String message;
  final IconData? icon;
  final String? positiveBtnTxt;

  /// 1.23.0 P24：危险操作（删除）：确认按钮危险色实底，「取消」中性文字按钮
  final bool destructive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    return AlertDialog(
      icon: icon != null ? Icon(icon) : null,
      title: Text(title),
      content: ConstrainedBox(constraints: AlertDialogConst.boxConstraints, child: Text(message)),
      actions: [
        TextButton(
          key: const ValueKey('confirm_cancel'),
          style: destructive ? museNeutralTextStyle(Theme.of(context).colorScheme) : null,
          onPressed: () => context.pop(false),
          child: Text(t.common.cancel),
        ),
        if (destructive)
          FilledButton(key: const ValueKey('confirm_danger'), style: museDangerFilledStyle(), onPressed: () => context.pop(true), child: Text(positiveBtnTxt ?? t.common.ok))
        else
          TextButton(key: const ValueKey('confirm_ok'), onPressed: () => context.pop(true), child: Text(positiveBtnTxt ?? t.common.ok)),
      ],
    );
  }
}
