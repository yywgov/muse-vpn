// 穿云 1.4.0 - settings pages added in 1.4: 外观, 节点, 分流 (presets / hosts / rule tester),
// 网络 (DNS), 同步与备份 and 统计. All built from the grouped-list widgets and design tokens.
// Network-affecting options start off; nothing here changes the default connection path.
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/muse/data/app_traffic_recorder.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/logic/app_traffic.dart';
import 'package:hiddify/features/muse/connections/conn_app.dart' show museAppLabelsProvider;
import 'package:hiddify/features/muse/data/windows_proxy_guard.dart';
import 'package:hiddify/features/muse/logic/quick_rules.dart';
import 'package:hiddify/features/muse/logic/gemini_route.dart' show museApplyGeminiRule;
import 'package:hiddify/features/muse/settings/ad_test_sheet.dart' show showMuseAdTestSheet;
import 'package:hiddify/features/muse/settings/diagnose_services.dart' show museGeminiRouteInfo;
import 'package:hiddify/features/muse/local_api/local_api_providers.dart' show museParseBlockedHosts, museBlockedHostsToRaw;
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/muse/widget/muse_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/activity/activity_page.dart' show museActivityTitle;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/log/model/log_level.dart' as log;
import 'package:hiddify/features/muse/data/crash_recorder.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/per_app_bypass.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/logic/latency_cache.dart';
import 'package:hiddify/features/muse/logic/net_tools.dart';
import 'package:hiddify/features/muse/logic/node_order.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart';
import 'package:hiddify/features/muse/logic/node_tools.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/features/muse/logic/stats_tools.dart';
import 'package:hiddify/features/muse/logic/sub_tools.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart' show museAskText, museNodeName;
import 'package:hiddify/features/muse/settings/android_settings.dart';
import 'package:hiddify/features/muse/settings/color_choice_picker.dart';
import 'package:hiddify/features/muse/settings/ui_theme_picker.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart' show MuseUiTheme;
import 'package:hiddify/features/muse/settings/home_look_picker.dart';
import 'package:hiddify/features/muse/settings/theme_preview_page.dart';
import 'package:hiddify/features/muse/settings/route_trace_page.dart';
import 'package:hiddify/features/muse/settings/scenes_page.dart';
import 'package:hiddify/features/muse/settings/windows_settings.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_segmented.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/profile/notifier/profiles_update_notifier.dart' show museAutoUpdateChoices, museAutoUpdateLabel;
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';

part 'appearance_page.dart';
part 'privacy_settings_page.dart';
part 'node_settings_page.dart';
part 'developer_page.dart';
part 'routing_pages.dart';
part 'network_page.dart';
part 'stats_page.dart';

/// Opens a settings sub-page.
Future<void> musePushPage(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

void _toast(WidgetRef ref, String text, {bool error = false}) {
  try {
    final n = ref.read(inAppNotificationControllerProvider);
    error ? n.showErrorToast(text) : n.showSuccessToast(text);
  } catch (_) {}
}

/// 1.5.0 #59: this app's rule file, or else Clash / Surge rule lines converted.
Future<void> _importRulesText(WidgetRef ref, String text) async {
  List<Rule>? rules;
  var skipped = 0;
  try {
    rules = museImportRules(text);
  } catch (_) {
    final conv = museConvertClashRules(text);
    if (conv.converted > 0) {
      rules = conv.rules;
      skipped = conv.skipped;
    }
  }
  if (rules == null || rules.isEmpty) {
    _toast(ref, '没有可导入的规则', error: true);
    return;
  }
  await ref.read(rulesNotifierProvider.notifier).museImport(rules);
  _toast(ref, '已导入 ${rules.length} 条规则${skipped > 0 ? '，$skipped 行无法转换已跳过' : ''}');
}

/// A one-of-N choice as a dialog; null when dismissed.
Future<T?> musePick<T>(BuildContext context, String title, List<(T, String)> options, T current) => showMuseDialog<T>(
  context: context,
  builder: (c) => SimpleDialog(
    title: Text(title),
    children: [
      for (final (value, label) in options)
        ListTile(
          key: ValueKey('pick_$label'),
          title: Text(label),
          trailing: value == current ? Icon(Icons.check_outlined, color: museBrandOf(context), size: MuseIconSize.small) : null,
          onTap: () => Navigator.of(c).pop(value),
        ),
    ],
  ),
);

// ======================================================================= files

/// Saves [text] as [name] (Android: the system save dialog; Windows: a save-as dialog).
Future<bool> museSaveTextFile(BuildContext context, String name, String text) async {
  try {
    final bytes = utf8.encode(text);
    final path = await FilePicker.platform.saveFile(fileName: name, bytes: bytes);
    if (path == null) return false;
    if (!PlatformUtils.isAndroid && !PlatformUtils.isIOS) await File(path).writeAsBytes(bytes);
    return true;
  } catch (_) {
    return false;
  }
}

/// Picks a text file; null when cancelled or unreadable.
Future<String?> museOpenTextFile() async {
  try {
    final r = await FilePicker.platform.pickFiles(withData: true);
    final f = r?.files.firstOrNull;
    if (f == null) return null;
    final data = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
    return data == null ? null : utf8.decode(data, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

// ======================================================================= 确认弹窗
// 1.25.0：备份与恢复删去后，确认弹窗留在这里（开发者选项等处用）。
/// A yes / no question; false when dismissed.
/// 1.23.0 P24：[destructive] = 危险操作，确认按钮危险色实底、「取消」中性。
Future<bool> museConfirm(BuildContext context, {required String title, required String message, String okText = '确定', bool destructive = false}) async =>
    await showMuseDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            key: const ValueKey('confirm_cancel'),
            style: destructive ? museNeutralTextStyle(Theme.of(c).colorScheme) : null,
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: ValueKey(destructive ? 'confirm_danger' : 'confirm_ok'),
            style: destructive ? museDangerFilledStyle() : null,
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(okText),
          ),
        ],
      ),
    ) ??
    false;

