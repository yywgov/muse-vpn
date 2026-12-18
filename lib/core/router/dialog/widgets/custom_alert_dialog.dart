import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/features/muse/logic/error_text.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CustomAlertDialog extends HookConsumerWidget {
  const CustomAlertDialog({super.key, this.title, required this.message, this.raw = ''});

  final String? title;
  final String message;

  /// 穿云 1.35.2：英文原文（内核 / 系统给的），默认收起，点「查看原文」展开
  final String raw;

  /// 穿云 1.35.2：标题与正文先经中文映射层（logic/error_text.dart），英文原文单独收进 [raw]。
  factory CustomAlertDialog.fromErr(({String type, String? message}) err) {
    final c = museChinesePair(err);
    return CustomAlertDialog(title: c.message == null ? null : c.type, message: c.message ?? c.type, raw: c.raw);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final open = useState(false);
    return AlertDialog(
      title: title != null ? Text(title!) : null,
      content: SingleChildScrollView(
        child: SizedBox(
          width: MuseSize.dialogText,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              if (raw.isNotEmpty) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const ValueKey('alert_raw_toggle'),
                    onPressed: () => open.value = !open.value,
                    child: Text(open.value ? '收起原文' : '查看原文'),
                  ),
                ),
                if (open.value)
                  SelectableText(raw, key: const ValueKey('alert_raw'), textDirection: TextDirection.ltr, style: MuseType.caption(context)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            context.pop();
          },
          child: Text(t.common.ok),
        ),
      ],
    );
  }
}
