import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/notification/toast_hover_pause.dart';
import 'package:hiddify/features/muse/logic/error_text.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:toastification/toastification.dart';

part 'in_app_notification_controller.g.dart';

@Riverpod(keepAlive: true)
InAppNotificationController inAppNotificationController(Ref ref) {
  return InAppNotificationController();
}

enum NotificationType { info, error, success }

/// A button at the end of a toast, such as Undo. Pressing it also closes the toast.
typedef ToastAction = ({String label, VoidCallback onPressed});

class InAppNotificationController with AppLogger {
  ToastificationItem? _show(String message, {NotificationType type = NotificationType.info, ToastAction? action}) {
    // Notifications raised during bootstrap (before runApp) have no overlay to
    // attach to, and toastification throws when it cannot find one. Swallow
    // that so a notification can never abort startup or crash the app.
    try {
      toastification.dismissAll();
      final text = Text(message, maxLines: 6, softWrap: true, overflow: TextOverflow.ellipsis);
      late final ToastificationItem item;
      return item = toastification.show(
        title: ToastHoverPause(
          item: () => item,
          child: action == null
              ? text
              : Row(
                  children: [
                    Expanded(child: text),
                    // in the color of the toast's icon
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: type._toastificationType.color),
                      onPressed: () {
                        toastification.dismiss(item);
                        action.onPressed();
                      },
                      child: Text(action.label),
                    ),
                  ],
                ),
        ),
        // the button's own padding stands in for the toast's at the end
        padding: action == null ? null : const EdgeInsetsDirectional.fromSTEB(MuseSpace.s16 + MuseSpace.s4, MuseSpace.s16, MuseSpace.s4, MuseSpace.s16),
        type: type._toastificationType,
        // 穿云 1.5.0: one place (bottom centre, above the tab bar) and one colour per kind —
        // error red, success green, info brand blue (the app's palette, not the package's)
        primaryColor: type.museColor,
        alignment: MuseToast.alignment,
        margin: MuseToast.margin,
        // 4 s, a Material 3 snackbar's time; 8 s with a button, to read it and reach the button
        autoCloseDuration: action == null ? const Duration(seconds: 4) : const Duration(seconds: 8),
        style: ToastificationStyle.flat,
        // see ToastHoverPause
        pauseOnHover: false,
        showProgressBar: false,
        dragToClose: true,
        closeOnClick: true,
        // a hidden close button takes no room, so an action reaches the end of the toast
        closeButton: ToastCloseButton(
          showType: action == null ? CloseButtonShowType.onHover : CloseButtonShowType.none,
        ),
      );
    } catch (e, stackTrace) {
      loggy.warning("failed to show notification, overlay may not be ready", e, stackTrace);
      return null;
    }
  }

  /// 穿云 1.35.2：英文错误先换成中文（logic/error_text.dart）；认不出的显示「未知错误」，原文点「查看原文」展开。
  ToastificationItem? showErrorToast(String message) {
    final text = museUserText(message);
    if (text != message && museNeedsChinese(message)) {
      final e = museErrorText(message);
      if (e.unknown || text.endsWith('未知错误')) {
        return _show(
          text,
          type: NotificationType.error,
          action: (label: '查看原文', onPressed: () => _show(e.raw.isEmpty ? message : e.raw, type: NotificationType.error)),
        );
      }
    }
    return _show(text, type: NotificationType.error);
  }

  ToastificationItem? showSuccessToast(String message, {ToastAction? action}) =>
      _show(museUserText(message, error: false), type: NotificationType.success, action: action);

  ToastificationItem? showInfoToast(String message, {ToastAction? action}) => _show(museUserText(message, error: false), action: action);
}

extension NotificationTypeX on NotificationType {
  /// 穿云 1.5.0: the toast's accent colour.
  Color get museColor => switch (this) {
    NotificationType.success => MuseToast.success,
    NotificationType.error => MuseToast.error,
    NotificationType.info => MuseToast.info,
  };

  ToastificationType get _toastificationType => switch (this) {
    NotificationType.success => ToastificationType.success,
    NotificationType.error => ToastificationType.error,
    NotificationType.info => ToastificationType.info,
  };
}
