// 穿云 1.38.0 - 订阅弹层改版：当前订阅卡「已用」行与「立即更新」、每行更新失败写出来、顶部订阅个数与
// 「全部更新」更新中不可再点、没有订阅时的说明；不加转圈 / 常驻动画。
import 'dart:io';

import 'package:fpdart/fpdart.dart' show Unit;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/logic/subs_view.dart';
import 'package:hiddify/features/muse/nodes/subs_sheet.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Profiles extends ProfilesNotifier {
  _Profiles(this.list);
  final List<ProfileEntity> list;
  @override
  Stream<List<ProfileEntity>> build() => Stream.value(list);
}

/// 一个订阅「上次更新失败」，其余正常
class _Upd extends UpdateProfileNotifier {
  _Upd(this.mode);
  final String mode;
  @override
  AsyncValue<Unit?> build(String id) {
    if (mode == 'fail' && id == 'p2') return AsyncError(Exception('x'), StackTrace.empty);
    if (mode == 'loading' && id == 'p1') return const AsyncLoading();
    return const AsyncData(null);
  }
}

const _gb = 1 << 30;

List<ProfileEntity> _profiles() => [
  ProfileEntity.remote(
    id: 'p1',
    active: true,
    name: '机场订阅',
    url: 'https://sub.example.com/a',
    lastUpdate: DateTime.now().subtract(const Duration(hours: 3)),
    subInfo: SubscriptionInfo(upload: 3 * _gb, download: 30 * _gb, total: 120 * _gb, expire: DateTime.now().add(const Duration(days: 29, hours: 2))),
  ),
  ProfileEntity.remote(id: 'p2', active: false, name: '备用订阅', url: 'https://sub.example.com/b', lastUpdate: DateTime(2026, 11, 1)),
];

Future<void> _pump(WidgetTester t, {List<ProfileEntity>? profiles, String mode = ''}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWith((ref) async => sp),
      profilesNotifierProvider.overrideWith(() => _Profiles(profiles ?? _profiles())),
      for (final id in ['p1', 'p2', 'l1']) updateProfileNotifierProvider(id).overrideWith(() => _Upd(mode)),
    ],
  );
  addTearDown(c.dispose);
  await t.runAsync(() => c.read(sharedPreferencesProvider.future));
  await t.runAsync(() => c.read(translationsProvider.future));
  t.view.physicalSize = const Size(390, 844) * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final theme = AppTheme(AppThemeMode.light, '');
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: theme.lightTheme(null), home: const Scaffold(body: MuseSubsPanel())),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('文字逻辑', () {
    test('已用行：用量与占比；用了一点写 <1%；总量未知不写', () {
      expect(museSubUsedLine(upload: 3 * _gb, download: 30 * _gb, total: 120 * _gb), '已用 33.0 GB · 28%');
      expect(museSubUsedLine(upload: 0, download: 1 << 20, total: 120 * _gb), '已用 1.0 MB · <1%');
      expect(museSubUsedLine(upload: 0, download: 0, total: 120 * _gb), '已用 0 B · 0%');
      expect(museSubUsedLine(upload: 200 * _gb, download: 0, total: 120 * _gb), '已用 200 GB · 100%');
      expect(museSubUsedLine(upload: 1, download: 1, total: 0), isNull);
    });
    test('更新状态：正在更新 > 失败 > 多久前更新', () {
      final now = DateTime(2026, 12, 22, 12);
      final at = now.subtract(const Duration(hours: 3));
      expect(museSubUpdateState(updating: true, failed: true, lastUpdate: at, now: now), '正在更新…');
      expect(museSubUpdateState(updating: false, failed: true, lastUpdate: at, now: now), '更新失败，可再试一次');
      expect(museSubUpdateState(updating: false, failed: false, lastUpdate: at, now: now), '3 小时前更新');
    });
    test('全部更新：更新中不可点并说进度', () {
      expect(museSubsUpdateAllState(remotes: 3, updating: 0), (enabled: true, tooltip: '更新全部订阅'));
      expect(museSubsUpdateAllState(remotes: 3, updating: 2), (enabled: false, tooltip: '正在更新 2 / 3 个订阅'));
      expect(museSubsUpdateAllState(remotes: 0, updating: 0).enabled, isFalse);
    });
  });

  group('订阅弹层', () {
    testWidgets('当前订阅卡：剩余、已用行、立即更新按钮（≥48 高）；标题后写订阅个数', (t) async {
      await _pump(t);
      expect(find.byKey(const ValueKey('subs_current_card')), findsOneWidget);
      expect(find.text('剩 87 GB / 120 GB'), findsOneWidget);
      expect(find.text('已用 33.0 GB · 28%'), findsOneWidget);
      final up = find.byKey(const ValueKey('subs_current_update'));
      expect(up, findsOneWidget);
      expect(find.descendant(of: up, matching: find.text('立即更新')), findsOneWidget);
      expect(t.getSize(up).height, greaterThanOrEqualTo(48));
      expect(find.descendant(of: find.byKey(const ValueKey('subs_current_card')), matching: find.byKey(const ValueKey('subs_current_update'))), findsOneWidget);
      // 只有当前订阅有这个按钮
      expect(find.text('立即更新'), findsOneWidget);
      expect(find.text('2 个'), findsOneWidget);
      expect(t.widget<IconButton>(find.byKey(const ValueKey('subs_update_all'))).onPressed, isNotNull);
    });

    testWidgets('上次更新失败：那一行写「更新失败，可再试一次」', (t) async {
      await _pump(t, mode: 'fail');
      final meta = t.widget<Text>(find.byKey(const ValueKey('subs_meta_p2')));
      expect(meta.data, '更新失败，可再试一次');
      expect(t.widget<Text>(find.byKey(const ValueKey('subs_meta_p1'))).data, contains('小时前更新'));
    });

    testWidgets('当前订阅更新中：按钮写「正在更新…」且不可点，全部更新也不可点', (t) async {
      await _pump(t, mode: 'loading');
      final up = t.widget<OutlinedButton>(find.byKey(const ValueKey('subs_current_update')));
      expect(up.onPressed, isNull);
      expect(find.descendant(of: find.byKey(const ValueKey('subs_current_update')), matching: find.text('正在更新…')), findsOneWidget);
      final all = t.widget<IconButton>(find.byKey(const ValueKey('subs_update_all')));
      expect(all.onPressed, isNull);
      expect(all.tooltip, '正在更新 1 / 2 个订阅');
      // 不转圈
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('没有订阅：弹层写清下一步，不写个数', (t) async {
      await _pump(t, profiles: const []);
      expect(find.byKey(const ValueKey('subs_empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('subs_count')), findsNothing);
      expect(find.byKey(const ValueKey('subs_update_all')), findsNothing);
    });

    testWidgets('本地配置：没有立即更新按钮', (t) async {
      await _pump(t, profiles: [ProfileEntity.local(id: 'l1', active: true, name: '本地', lastUpdate: DateTime(2026, 12, 1))]);
      expect(find.byKey(const ValueKey('subs_current_update')), findsNothing);
      expect(find.byKey(const ValueKey('subs_count')), findsNothing);
    });
  });

  test('弹层源码：不加转圈与常驻动画，文件不超过 1000 行', () {
    final src = File('lib/features/muse/nodes/subs_sheet.dart').readAsStringSync();
    for (final banned in ['CircularProgressIndicator', 'repeat(', 'AnimationController', 'RadialGradient', 'SweepGradient']) {
      expect(src, isNot(contains(banned)), reason: banned);
    }
    expect(src.split('\n').length, lessThanOrEqualTo(1000));
  });

  group('排版（大字号 / 长名）', () {
    testWidgets('长订阅名 + 1.6 倍字号：不溢出', (t) async {
      final long = '这是一个名字特别特别长的订阅 Airport-Premium-2026 ' * 3;
      await _pump(t, profiles: [
        ProfileEntity.remote(id: 'p1', active: true, name: long, url: 'https://sub.example.com/a', lastUpdate: DateTime.now(),
            subInfo: SubscriptionInfo(upload: 3 * _gb, download: 30 * _gb, total: 120 * _gb, expire: DateTime.now().add(const Duration(days: 29)))),
        ProfileEntity.remote(id: 'p2', active: false, name: long, url: 'https://sub.example.com/b', lastUpdate: DateTime.now(),
            subInfo: SubscriptionInfo(upload: 3 * _gb, download: 30 * _gb, total: 120 * _gb, expire: DateTime.now().add(const Duration(days: 9)))),
      ]);
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('subs_count')), findsOneWidget);
    });
  });
}
