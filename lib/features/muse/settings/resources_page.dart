// 穿云 1.6.0 C10 - 设置 › 资源: the rule-sets the app ships (name, kind, size, when the copy on this
// device was written, 修复 = copy the missing / damaged ones again) and the remote rule-sets the
// user added (managed in 分流 › 远程规则集, one tap away). Reading the files happens off the first
// frame, so opening 设置 is not slowed down.
// 1.9.0 #8: 内核与资源 — one page for 内核 / 内核版本 (Windows and Android), Geo 数据库 (the
// geosite / geoip files that ship with the app) and 规则集 (the ones the user added).
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/bundled_rule_sets.dart';
import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/data/rule_set_updater.dart';
import 'package:hiddify/features/muse/logic/rule_set_update.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/node_order.dart' show museBytes;
import 'package:hiddify/features/muse/logic/resources.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/features/muse/logic/stats_tools.dart' show museShortDateTime;
import 'package:hiddify/features/muse/settings/core_kind_section.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class MuseResourcesPage extends HookConsumerWidget {
  const MuseResourcesPage({super.key, this.baseDir, this.showCore, this.desktop});

  /// for tests; otherwise the app's base directory
  final String? baseDir;

  /// 1.9.0 #8: the 内核 section; null = on Windows and Android (tests pass it)
  final bool? showCore;

  /// passed to the 内核 section (tests); null = the real platform
  final bool? desktop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final files = useState<List<MuseRuleSetFile>?>(null);
    final busy = useState(false);
    final remote = museParseRemoteRuleSets(ref.watch(MusePrefs.remoteRuleSets));

    Future<String?> dir() async {
      if (baseDir != null) return baseDir;
      try {
        return (await ref.read(appDirectoriesProvider.future)).baseDir.absolute.path;
      } catch (_) {
        return null;
      }
    }

    Future<void> load() async {
      final d = await dir();
      if (!context.mounted) return;
      files.value = d == null ? [for (final n in museBundledRuleSets) MuseRuleSetFile(n)] : museReadRuleSetFiles(d, museBundledRuleSets);
    }

    useEffect(() {
      Future.microtask(load);
      return null;
    }, const []);

    Future<void> repair() async {
      if (busy.value) return;
      busy.value = true;
      try {
        final d = await dir();
        final copied = d == null ? 0 : await museInstallBundledRuleSets(d);
        await load();
        try {
          ref.read(inAppNotificationControllerProvider).showSuccessToast(copied == 0 ? '内置规则集完好' : '已补齐 $copied 个规则集');
        } catch (_) {}
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    // 1.35.2 #1：「更新规则」——点按才查（启动时每天最多自动查一次，见 bootstrap）；失败的规则集自动用内置版
    final updating = useState(false);
    Future<void> updateRules() async {
      if (updating.value) return;
      updating.value = true;
      try {
        final d = await dir();
        if (d == null) return;
        final prefs = await ref.read(sharedPreferencesProvider.future);
        final running = ref.read(serviceRunningProvider);
        final r = await MuseRuleSetUpdater.run(baseDir: d, prefs: prefs, proxyPort: running ? museEffectiveMixedPort(ref.read) : null);
        // 让界面与交给内核的地址跟上（偏好由更新器直接写入）
        ref.invalidate(MusePrefs.ruleSetUpdates);
        ref.invalidate(MusePrefs.ruleSetLastCheck);
        await load();
        try {
          final n = ref.read(inAppNotificationControllerProvider);
          r.reverted.isEmpty ? n.showSuccessToast(r.summary) : n.showErrorToast(r.summary);
        } catch (_) {}
      } finally {
        if (context.mounted) updating.value = false;
      }
    }

    final updates = MuseRuleSetUpdates.parse(ref.watch(MusePrefs.ruleSetUpdates));
    final lastCheck = DateTime.tryParse(ref.watch(MusePrefs.ruleSetLastCheck));

    final list = files.value;
    final present = list?.where((f) => f.present).toList() ?? const <MuseRuleSetFile>[];
    final mt = MuseTheme.of(context);

    return MuseScaffold(
      title: museCoreResourcesTitle,
      body: MuseGroupedBody(
        children: [
          if (showCore ?? (PlatformUtils.isWindows || PlatformUtils.isAndroid)) MuseCoreKindSection(desktop: desktop),
          MuseSection(
            header: '地理规则库',
            footer: 'GeoSite（域名）/ GeoIP（IP）规则集，随穿云提供，连接时直接使用，不用等下载；连接后每 $museRuleSetUpdateDays 天在后台自动更新为最新版。「更新规则」立即下载新版并逐个校验，失败的自动用内置版',
            children: [
              MuseTile(
                key: const ValueKey('res_builtin_summary'),
                leading: const Icon(Icons.inventory_2_outlined),
                title: '内置数据',
                subtitle: list == null ? '读取中…' : '本机 ${present.length} / ${list.length} 个 · 共 ${museBytes(museRuleSetTotal(present))}',
              ),
              if (list != null)
                for (final f in list)
                  MuseTile(
                    key: ValueKey('res_builtin_${f.name}'),
                    title: museRuleSetTitle(f.name),
                    subtitle: f.present
                        ? '${museRuleSetKind(f.name)} · ${museBytes(f.size!)} · ${museShortDateTime(f.modified!)} 写入'
                        : '${museRuleSetKind(f.name)} · 本机缺少，连接时下载',
                    trailing: f.present ? null : Icon(Icons.error_outline_outlined, size: MuseIconSize.small, color: mt.text3),
                  ),
              MuseTile(
                key: const ValueKey('res_update_rules'),
                leading: updating.value
                    ? const SizedBox(
                        width: MuseIconSize.small,
                        height: MuseIconSize.small,
                        child: CircularProgressIndicator(strokeWidth: MuseSize.spinnerStroke),
                      )
                    : const Icon(Icons.cloud_download_outlined),
                title: '更新规则',
                subtitle: [
                  if (updates.entries.isNotEmpty) '已更新 ${updates.entries.length} 个',
                  lastCheck == null ? '从未检查' : '上次检查 ${museShortDateTime(lastCheck.toLocal())}',
                ].join(' · '),
                onTap: updating.value ? null : updateRules,
              ),
              MuseTile(
                key: const ValueKey('res_repair'),
                leading: busy.value
                    ? const SizedBox(
                        width: MuseIconSize.small,
                        height: MuseIconSize.small,
                        child: CircularProgressIndicator(strokeWidth: MuseSize.spinnerStroke),
                      )
                    : const Icon(Icons.build_circle_outlined),
                title: '检查并修复',
                subtitle: '重新复制本机缺少或损坏的内置规则集',
                onTap: busy.value ? null : repair,
              ),
            ],
          ),
          // 1.20.3：只读——下载状态与来源；添加 / 删除只在 设置 › 分流规则 › 远程规则集
          MuseSection(
            header: '规则集',
            footer: '你添加的远程规则集：首次连接时下载，之后每 $museRuleSetUpdateDays 天在后台更新',
            children: [
              if (remote.isEmpty)
                const MuseTile(key: ValueKey('res_remote_empty'), leading: Icon(Icons.cloud_off_outlined), title: '没有远程规则集'),
              for (var i = 0; i < remote.length; i++)
                MuseTile(
                  key: ValueKey('res_remote_$i'),
                  leading: const Icon(Icons.cloud_outlined),
                  title: Uri.tryParse(remote[i].url)?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? remote[i].url,
                  subtitle: '${museOutboundTitle(remote[i].outbound)} · ${museRemoteRuleSetSource(remote[i].url)}',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 1.9.0 #8
const museCoreResourcesTitle = '内核与资源';
