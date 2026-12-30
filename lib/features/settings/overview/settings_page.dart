// 穿云 - 设置 tab.
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.
//
// 1.3.0: grouped cards (icon | label | trailing control), no explanatory small text.
// 1.10.0: eight rows — 外观, 自动连接, 分应用代理 (Android), 网络, 活动, 备份与同步, 内核与资源, 关于 —
// plus 开发者选项 once it was turned on. Everything else moved to the page it belongs to:
// 智能保持连接 → 自动连接; 高级 → 网络 › 高级; 统计 / 诊断 → 活动 tabs; 去广告 → 规则 › 分流;
// 订阅自动更新 → 订阅 › ⋯; 节点 → 节点 › ⋯ › 节点设置; Android 通用 / 隐私与后台 → 外观;
// Windows 电脑 → 网络 (运行模式), 自动连接 (静默启动), 外观 (窗口). 帮助与隐私 and 后台保活 are gone.
// 1.11.0: 备份与同步 is gone (导出 / 导入配置 on 关于); seven rows.
// 1.20.3：一级结构改为 外观、启动与断线、分流规则、网络、隐私与通知、活动、诊断、内核与资源、备份与恢复、关于（+ 开发者选项）。
// 1.22.0 F2：一级 6 组（连接与网络、订阅与节点、外观、自动化、诊断、关于），每行副标题是当前状态；搜索框常驻顶部。
// 1.25.0（用户 2026-12-11「设置里有些地方乱」）：去掉三个只有一两行的中转页（连接与网络 / 订阅与节点 / 关于），
// 所有入口直接排在设置首页的四组里——连接、订阅与节点、外观与隐私、帮助与关于；备份与恢复已删。
// Old names still find their new place through search (logic/settings_index.dart); every
// preference keeps its storage key.

import 'package:hiddify/features/muse/desktop/page_keys.dart';
import 'package:hiddify/features/muse/settings/ui_theme_picker.dart' show museUiThemeProvider;
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart' show MuseUiTheme;
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart' show MuseStagger;
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/features/auto_start/notifier/auto_start_notifier.dart';
import 'package:hiddify/features/muse/activity/activity_page.dart';
import 'package:hiddify/features/muse/config/rules_page.dart';
import 'package:hiddify/features/muse/nodes/subs_sheet.dart' show museOpenSubscriptions;
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/wifi_ssid.dart';
import 'package:hiddify/features/muse/logic/core_kind.dart';
import 'package:hiddify/features/muse/logic/net_tools.dart';
import 'package:hiddify/features/muse/logic/settings_index.dart';
import 'package:hiddify/features/muse/logic/terms.dart';
import 'package:hiddify/features/muse/settings/auto_connect_page.dart';
import 'package:hiddify/features/muse/settings/color_choice_picker.dart';
import 'package:hiddify/features/muse/settings/home_look_picker.dart' show museHomeChoiceTitle;
import 'package:hiddify/features/muse/settings/more_settings.dart';
import 'package:hiddify/features/muse/settings/resources_page.dart';
import 'package:hiddify/features/muse/settings/settings_search.dart';
import 'package:hiddify/features/muse/settings/theme_preview_page.dart';
import 'package:hiddify/features/muse/settings/diagnose_sheet.dart' show museDiagnosePath, museDiagnoseLocation;
import 'package:hiddify/features/muse/settings/wifi_mode_page.dart' show MuseWifiRulesPage;
import 'package:hiddify/features/muse/traffic/traffic_page.dart' show museRulesPageTitle, museTrafficRulesLocation;
import 'package:hiddify/features/settings/data/config_option_repository.dart' show ConfigOptions;
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/muse/home/home_data.dart' show museActiveProfileNameProvider;
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 1.25.0：设置首页的分组与行（按顺序；纯数据，测试用）。
/// 1.35.2 第二批 #4（做减法，不删功能）：少用的五项（内核与资源、节点设置、订阅修改、活动、开发者选项）收进
/// 「高级」（[museSettingsAdvancedRows]）；节点设置 / 订阅修改另有 节点 › ⋯、订阅 › ⋯ 入口，首页不再重复列。
/// [developer]：开发者选项打开后「高级」里才有那一行。
List<(String, List<String>)> museSettingsHomeGroups({required bool developer}) => [
  (museSettingsGroupConnect, const ['网络', museStartupTitle]),
  (museSubsGroupTitle, const ['订阅列表', '订阅设置']),
  (museSettingsGroupLook, const ['外观', musePrivacyTitle]),
  (museSettingsGroupHelp, const ['诊断', museAboutRowTitle, museAdvancedRowTitle]),
];

/// 1.35.2 第二批 #4：「高级」页的行（按顺序）。
List<String> museSettingsAdvancedRows({required bool developer}) => [
  '内核与资源',
  '节点设置',
  museOverrideTitle,
  '活动',
  if (developer) '开发者选项',
];

/// 1.35.2 第二批 #4：设置首页「高级」一行 / 页标题。
const museAdvancedRowTitle = '高级';

/// 设置首页的所有行（按顺序）。
List<String> museSettingsHomeRows({required bool android, required bool developer}) => [
  for (final (_, rows) in museSettingsHomeGroups(developer: developer)) ...rows,
];

/// 1.25.0 分组名。
const museSettingsGroupConnect = '连接';
const museSubsGroupTitle = '订阅与节点';
const museSettingsGroupLook = '外观与隐私';
const museSettingsGroupHelp = '帮助与关于';

/// 「关于穿云」一行。
const museAboutRowTitle = '关于穿云';

/// 1.22.0 F2：「自动化」一行的状态。
String museAutomationSummary(String auto) => auto == '关' ? '自动连接：关' : auto;

class SettingsPage extends HookConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final windows = PlatformUtils.isWindows || PlatformUtils.isMacOS; // 1.36.0：Mac 同电脑版
    // 1.20.3: 外观一行显示当前配色（原来显示深浅色，选了终端绿等主题时会对不上）
    final colors = ref.watch(museColorChoiceProvider);
    // 1.9.0 #5
    final autoSummary = museAutoConnectSummary(
      onDemand: ref.watch(MusePrefs.onDemand) && museOnDemandSsids(ref.watch(MusePrefs.wifiRules)).isNotEmpty,
      schedule: MuseSchedule.parse(ref.watch(MusePrefs.schedule)),
      autoStart: windows && (ref.watch(autoStartNotifierProvider).valueOrNull ?? false),
    );
    final version = ref.watch(appInfoProvider).valueOrNull?.version;

    // 1.5.0 #101: jump to a setting found by search (1.10.0 / 1.20.3 / 1.22.0: at its new place)
    void openEntry(MuseSettingEntry e) {
      switch (e.page) {
        case MuseSettingPage.autoConnect:
          musePushPage(context, const MuseAutoConnectPage());
        case MuseSettingPage.wifiRules:
          musePushPage(context, const MuseWifiRulesPage());
        case MuseSettingPage.advanced:
          musePushPage(context, const MuseNetworkPage(advancedOpen: true));
        case MuseSettingPage.network:
          musePushPage(context, const MuseNetworkPage());
        case MuseSettingPage.appearance:
          musePushPage(context, const MuseAppearancePage());
        case MuseSettingPage.privacy:
          musePushPage(context, const MusePrivacyPage());
        case MuseSettingPage.windowAdvanced:
          musePushPage(context, const MuseAppearancePage(windowAdvancedOpen: true));
        case MuseSettingPage.nodes || MuseSettingPage.nodesAdvanced:
          musePushPage(context, const MuseNodeSettingsPage());
        case MuseSettingPage.routing:
          museOpenRules(context);
        case MuseSettingPage.myRules:
          context.goNamed('routingOptions');
        case MuseSettingPage.overrides:
          museOpenRules(context, tab: MuseRulesTab.overrides);
        case MuseSettingPage.subscriptions:
          museOpenSubscriptions(context, ref);
        case MuseSettingPage.subSettings:
          musePushPage(context, const MuseSubSettingsPage());
        case MuseSettingPage.stats:
          context.go(museActivityLocation(MuseActivityTab.stats));
        case MuseSettingPage.diagnose:
          context.go(museDiagnoseLocation(section: museDiagnoseSectionForSetting(e.title)));
        case MuseSettingPage.developer:
          musePushPage(context, const MuseDeveloperPage());
        case MuseSettingPage.resources:
          musePushPage(context, const MuseResourcesPage());
        case MuseSettingPage.themePreview:
          musePushPage(context, const MuseThemePreviewPage());
        case MuseSettingPage.perApp:
          context.goNamed('perAppProxy');
        case MuseSettingPage.about:
          context.goNamed('about');
        case MuseSettingPage.advancedHome:
          musePushPage(context, const MuseAdvancedSettingsPage());
        case MuseSettingPage.openSource:
          context.goNamed('openSource');
        case MuseSettingPage.activity:
          context.go(museActivityLocation(museActivityTabForSetting(e.title)));
      }
    }

    Future<void> search() async {
      final picked = await showMuseSettingsSearch(context, developer: ref.read(MusePrefs.devMode));
      if (picked != null && context.mounted) openEntry(picked);
    }

    // 1.42.0：电脑版 Ctrl/Command + K
    ref.listen(museSettingsSearchRequest, (_, _) => search());
    final profiles = ref.watch(profilesNotifierProvider).valueOrNull ?? const <ProfileEntity>[];
    final activeSub = ref.watch(museActiveProfileNameProvider)?.trim() ?? '';

    return MuseScaffold(
      large: true,
      title: '设置',
      body: MuseGroupedBody(
        children: [
          // 1.22.0 F2：搜索框常驻列表顶部；点一下打开搜索，搜到的条目跳到它所在的页面
          Padding(
            padding: EdgeInsets.fromLTRB(MuseSpace.page(context), MuseSpace.s4, MuseSpace.page(context), MuseSpace.s8),
            child: MuseStagger(
              index: 0,
              child: MuseSettingsSearchBar(key: const ValueKey('settings_search'), onTap: search),
            ),
          ),
          // 1.25.0：连接——网络、自动化、内核与资源（原「连接与网络」中转页与「自动化」合在一组）
          MuseStagger(
            index: 1,
            child: MuseSection(
              key: const ValueKey('settings_section_connect'),
              header: museSettingsGroupConnect,
              children: [
                MuseTile(
                  key: const ValueKey('settings_network'),
                  leading: const MuseIconBadge(Icons.lan_outlined),
                  title: '网络',
                  subtitle: windows
                      ? '接管方式：${museTakeoverTitle(ref.watch(ConfigOptions.serviceMode))}'
                      : 'DNS、TLS 分片、IPv6',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => musePushPage(context, const MuseNetworkPage()),
                ),
                // 1.9.0 #5 自动连接；1.20.3「启动与断线」；1.22.0 F2：「自动化」（开机自启、断线处理、Wi‑Fi 规则、定时）
                MuseTile(
                  key: const ValueKey('settings_auto_connect'),
                  leading: const MuseIconBadge(Icons.schedule_outlined),
                  title: museStartupTitle,
                  subtitle: museAutomationSummary(autoSummary),
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => musePushPage(context, const MuseAutoConnectPage()),
                ),
                // 1.35.0：流量栏删去，原来的「规则」与「连接」两段回到这里（功能不删）
                MuseTile(
                  key: const ValueKey('settings_rules'),
                  title: museRulesPageTitle,
                  chevron: true,
                  onTap: () => context.go(museTrafficRulesLocation),
                ),
              ],
            ),
          ),
          MuseStagger(
            index: 2,
            child: MuseSection(
              key: const ValueKey('settings_section_subs'),
              header: museSubsGroupTitle,
              children: [
                MuseTile(
                  key: const ValueKey('settings_subs_list'),
                  leading: const MuseIconBadge(Icons.layers_outlined),
                  title: '订阅列表',
                  subtitle: activeSub.isEmpty ? '还没有订阅' : '当前：$activeSub',
                  subtitleMaxLines: 1,
                  trailing: profiles.isEmpty ? null : Text('${profiles.length} 个'),
                  chevron: true,
                  onTap: () => museOpenSubscriptions(context, ref),
                ),
                MuseTile(
                  key: const ValueKey('settings_sub_settings'),
                  leading: const MuseIconBadge(Icons.update_outlined),
                  title: '订阅设置',
                  subtitle: '自动更新、更新方式、订阅 UA',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => musePushPage(context, const MuseSubSettingsPage()),
                ),
              ],
            ),
          ),
          MuseStagger(
            index: 3,
            child: MuseSection(
              key: const ValueKey('settings_section_look'),
              header: museSettingsGroupLook,
              children: [
                MuseTile(
                  key: const ValueKey('theme_mode'),
                  leading: const MuseIconBadge(Icons.palette_outlined),
                  title: '外观',
                  // 1.25.0 打磨：与其他行一样写成「名称：值」
                  // 1.39.0：飞行仪表台时写主题名（经典主题照旧写首页风格）
                  subtitle: ref.watch(museUiThemeProvider) == MuseUiTheme.flight ? '主题：${MuseUiTheme.flight.title} · 配色：${colors.title}' : '配色：${colors.title} · 首页：${museHomeChoiceTitle(ref)}',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => musePushPage(context, const MuseAppearancePage()),
                ),
                // 1.20.3：隐私 + Android 通知
                MuseTile(
                  key: const ValueKey('settings_privacy_home'),
                  leading: const MuseIconBadge(Icons.shield_outlined),
                  title: musePrivacyTitle,
                  subtitle: '隐私模式、截屏保护、通知',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => musePushPage(context, const MusePrivacyPage()),
                ),
              ],
            ),
          ),
          MuseStagger(
            index: 4,
            child: MuseSection(
              key: const ValueKey('settings_section_help'),
              header: museSettingsGroupHelp,
              children: [
                // 1.20.3：唯一的诊断入口
                MuseTile(
                  key: const ValueKey('settings_diagnose'),
                  leading: const MuseIconBadge(Icons.medical_services_outlined),
                  title: '诊断',
                  subtitle: ref.watch(MusePrefs.logCapture) ? '日志记录：开' : '日志记录：关',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => context.go(museDiagnosePath),
                ),
                MuseTile(
                  key: const ValueKey('settings_about'),
                  leading: const MuseIconBadge(Icons.info_outlined),
                  title: museAboutRowTitle,
                  subtitle: version == null ? '版本、检查更新、开源许可' : '版本 $version',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => context.goNamed('about'),
                ),
                // 1.35.2 第二批 #4：少用项收进「高级」
                MuseTile(
                  key: const ValueKey('settings_advanced_home'),
                  leading: const MuseIconBadge(Icons.tune_outlined),
                  title: museAdvancedRowTitle,
                  subtitle: '内核与资源、节点设置、订阅修改、活动等',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => musePushPage(context, const MuseAdvancedSettingsPage()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 1.35.2 第二批 #4：设置 › 高级——少用的几项（功能、存储键、搜索都不变，搜索直接跳到各自页面）。
class MuseAdvancedSettingsPage extends ConsumerWidget {
  const MuseAdvancedSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final android = PlatformUtils.isAndroid;
    final windows = PlatformUtils.isWindows;
    final core = (windows || android) ? MuseCoreKind.fromKey(ref.watch(MusePrefs.coreKind)).title : null;
    final devMode = ref.watch(MusePrefs.devMode);
    return MuseScaffold(
      title: museAdvancedRowTitle,
      body: MuseGroupedBody(
        children: [
          MuseSection(
            key: const ValueKey('settings_section_advanced'),
            children: [
              // 1.6.0 C10; 1.9.0 #8: 内核 (Windows / Android) + 资源 on one page
              MuseTile(
                key: const ValueKey('settings_resources'),
                leading: const MuseIconBadge(Icons.memory_outlined),
                title: '内核与资源',
                subtitle: core == null ? '规则集与数据库' : '当前：$core',
                subtitleMaxLines: 1,
                chevron: true,
                onTap: () => musePushPage(context, const MuseResourcesPage()),
              ),
              MuseTile(
                key: const ValueKey('settings_node_settings'),
                leading: const MuseIconBadge(Icons.language_outlined),
                title: '节点设置',
                subtitle: '节点名美化、隐藏重复、筛选',
                subtitleMaxLines: 1,
                chevron: true,
                onTap: () => musePushPage(context, const MuseNodeSettingsPage()),
              ),
              MuseTile(
                key: const ValueKey('settings_overrides'),
                leading: const MuseIconBadge(Icons.edit_note_outlined),
                title: museOverrideTitle,
                subtitle: '追加节点组、改规则，不改订阅原文',
                subtitleMaxLines: 1,
                chevron: true,
                onTap: () => museOpenRules(context, tab: MuseRulesTab.overrides),
              ),
              MuseTile(
                key: const ValueKey('settings_activity'),
                leading: const MuseIconBadge(Icons.receipt_long_outlined),
                title: '活动',
                subtitle: '实时连接、日志、DNS、统计',
                subtitleMaxLines: 1,
                chevron: true,
                onTap: () => context.go(museActivityLocation(MuseActivityTab.connections)),
              ),
              // 1.6.0 C10 (#127): only after 关于's icon was tapped 7 times
              if (devMode)
                MuseTile(
                  key: const ValueKey('settings_developer'),
                  leading: const MuseIconBadge(Icons.developer_mode_outlined),
                  title: '开发者选项',
                  // 1.25.0 打磨：和同组其他行一样带一行说明
                  subtitle: '调试日志、测速参数',
                  subtitleMaxLines: 1,
                  chevron: true,
                  onTap: () => musePushPage(context, const MuseDeveloperPage()),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 1.22.0 F2：设置顶部常驻的搜索框（只是入口，点了打开搜索面板，输入框在面板里）。
class MuseSettingsSearchBar extends StatelessWidget {
  const MuseSettingsSearchBar({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    return Semantics(
      button: true,
      label: museZh('搜索设置'),
      excludeSemantics: true,
      child: Material(
        color: mt.inner,
        shape: MuseShape.full,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: MuseSize.button),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s12),
              child: Row(
                children: [
                  Icon(Icons.search_outlined, size: MuseIconSize.small, color: mt.text2),
                  const SizedBox(width: MuseSpace.s8),
                  Expanded(
                    // 1.37.0 排版：大字号下整句放不下时只写「搜索设置」，不截成「…主」
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final style = MuseType.body(context).copyWith(color: mt.text2);
                        const full = '搜索设置，如 DNS、去广告、主题';
                        final tp = TextPainter(
                          text: TextSpan(text: museZh(full), style: DefaultTextStyle.of(context).style.merge(style)),
                          textDirection: TextDirection.ltr,
                          textScaler: MediaQuery.textScalerOf(context),
                          maxLines: 1,
                        )..layout(maxWidth: box.maxWidth);
                        final fits = !tp.didExceedMaxLines;
                        tp.dispose();
                        return Text(fits ? full : '搜索设置', maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A one-of-N choice as a simple dialog; null when dismissed.
Future<T?> museSettingPick<T>(BuildContext context, String title, List<(T, String)> options, T current) =>
    showMuseDialog<T>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(title),
        children: [
          for (final (value, label) in options)
            ListTile(
              key: ValueKey('pick_$label'),
              title: Text(label),
              trailing: value == current
                  ? Icon(Icons.check_outlined, color: museBrandOf(context), size: MuseIconSize.small)
                  : null,
              onTap: () => Navigator.of(c).pop(value),
            ),
        ],
      ),
    );

/// A green dot at the end of a row whose feature is on.
class MuseStatusDot extends StatelessWidget {
  const MuseStatusDot({super.key, this.color = MusePalette.green});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: MuseSize.dot,
    height: MuseSize.dot,
    margin: const EdgeInsets.only(right: MuseSpace.s8),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

