// 穿云 1.42.0 - 场景一键切换：把「分流模式、按类别选出口、远程 DNS、去广告档、自动最快范围、Gemini 专用分流」
// 这几项存成一个有名字的场景，手动点一下就全部换过去（不自动监听 Wi‑Fi，不在后台切）。
// 纯逻辑（测试 v1420_scene_test）；读写偏好在 settings/scenes_page.dart。
// Part of 穿云 (GPLv3).

import 'dart:convert';

import 'package:hiddify/features/muse/logic/category_exit.dart';

/// 一个场景记下的设置。字段都是偏好里存的原样字符串 / 布尔。
class MuseScene {
  const MuseScene({
    required this.name,
    required this.routeMode,
    required this.categoryExits,
    required this.remoteDns,
    required this.adBlock,
    required this.autoRegion,
    required this.geminiRoute,
  });

  final String name;

  /// 'rule' / 'global'
  final String routeMode;

  /// MusePrefs.categoryExits 的 JSON
  final String categoryExits;
  final String remoteDns;

  /// 'off' / 'gentle' / 'strong'
  final String adBlock;

  /// '' = 全部地区
  final String autoRegion;
  final bool geminiRoute;

  MuseScene renamed(String n) =>
      MuseScene(name: n, routeMode: routeMode, categoryExits: categoryExits, remoteDns: remoteDns, adBlock: adBlock, autoRegion: autoRegion, geminiRoute: geminiRoute);

  Map<String, Object> toJson() => {
    'name': name,
    'route_mode': routeMode,
    'category_exits': categoryExits,
    'remote_dns': remoteDns,
    'ad_block': adBlock,
    'auto_region': autoRegion,
    'gemini_route': geminiRoute,
  };

  static MuseScene? fromJson(Object? j) {
    if (j is! Map) return null;
    final name = '${j['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    final mode = '${j['route_mode'] ?? 'rule'}';
    final ad = '${j['ad_block'] ?? 'gentle'}';
    return MuseScene(
      name: name,
      routeMode: mode == 'global' ? 'global' : 'rule',
      categoryExits: museCategoryExitsToRaw(museParseCategoryExits('${j['category_exits'] ?? '{}'}')),
      remoteDns: '${j['remote_dns'] ?? ''}'.trim(),
      adBlock: const ['off', 'gentle', 'strong'].contains(ad) ? ad : 'gentle',
      autoRegion: '${j['auto_region'] ?? ''}'.trim(),
      geminiRoute: j['gemini_route'] != false,
    );
  }

  /// 和 [other] 比，设置是不是一样（不比名字）。
  bool sameSettings(MuseScene other) => museSceneChanges(this, other).isEmpty;
}

/// 场景最多存几个。
const museSceneMax = 12;

List<MuseScene> museParseScenes(String raw) {
  try {
    final j = jsonDecode(raw);
    if (j is! List) return const [];
    final seen = <String>{};
    return [
      for (final e in j)
        if (MuseScene.fromJson(e) case final s? when seen.add(s.name)) s,
    ];
  } catch (_) {
    return const [];
  }
}

String museScenesToRaw(List<MuseScene> list) => jsonEncode([for (final s in list) s.toJson()]);

/// 存（同名覆盖，位置不变；新的放最后）。超过上限时不存，返回 null。
List<MuseScene>? museSaveScene(List<MuseScene> list, MuseScene scene) {
  final i = list.indexWhere((s) => s.name == scene.name);
  if (i >= 0) return [...list]..[i] = scene;
  if (list.length >= museSceneMax) return null;
  return [...list, scene];
}

List<MuseScene> museDeleteScene(List<MuseScene> list, String name) => [for (final s in list) if (s.name != name) s];

/// 从 [from] 切到 [to] 会改哪几项（中文，一项一行）；空 = 没有变化。
List<String> museSceneChanges(MuseScene from, MuseScene to, {String Function(String code)? regionLabel}) {
  String mode(String m) => m == 'global' ? '全局' : '规则';
  String ad(String a) => switch (a) {
    'off' => '关',
    'strong' => '强力',
    _ => '温和',
  };
  String region(String c) => c.isEmpty ? '全部地区' : (regionLabel?.call(c) ?? c);
  String cat(String raw) => museCategorySummary(museParseCategoryExits(raw), regionLabel: region);
  return [
    if (from.routeMode != to.routeMode) '分流模式：${mode(from.routeMode)} → ${mode(to.routeMode)}',
    if (museCategoryExitsToRaw(museParseCategoryExits(from.categoryExits)) != museCategoryExitsToRaw(museParseCategoryExits(to.categoryExits)))
      '按类别选出口：${cat(from.categoryExits)} → ${cat(to.categoryExits)}',
    if (from.remoteDns != to.remoteDns && to.remoteDns.isNotEmpty) '远程 DNS：${from.remoteDns} → ${to.remoteDns}',
    if (from.adBlock != to.adBlock) '去广告：${ad(from.adBlock)} → ${ad(to.adBlock)}',
    if (from.autoRegion != to.autoRegion) '自动最快范围：${region(from.autoRegion)} → ${region(to.autoRegion)}',
    if (from.geminiRoute != to.geminiRoute) 'Gemini 专用分流：${from.geminiRoute ? '开' : '关'} → ${to.geminiRoute ? '开' : '关'}',
  ];
}

/// 当前设置和哪个场景一模一样（列表里标「正在用」）；没有返回 null。
String? museActiveScene(List<MuseScene> list, MuseScene current) {
  for (final s in list) {
    if (s.sameSettings(current)) return s.name;
  }
  return null;
}

/// 列表里一个场景的一行概要：「规则 · AI 🇺🇸 美国 · 去广告温和」。
String museSceneSummary(MuseScene s, {String Function(String code)? regionLabel}) {
  String region(String c) => regionLabel?.call(c) ?? c;
  final cats = museParseCategoryExits(s.categoryExits);
  return [
    s.routeMode == 'global' ? '全局' : '规则',
    if (cats.isNotEmpty) museCategorySummary(cats, regionLabel: region),
    '去广告${switch (s.adBlock) {
      'off' => '关',
      'strong' => '强力',
      _ => '温和',
    }}',
    if (s.autoRegion.isNotEmpty) '自动最快限 ${region(s.autoRegion)}',
    if (!s.geminiRoute) 'Gemini 专用分流关',
  ].join(' · ');
}
