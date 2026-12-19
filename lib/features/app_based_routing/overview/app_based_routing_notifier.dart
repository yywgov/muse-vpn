import 'dart:async';

import 'package:hiddify/core/model/region.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/app_based_routing/data/auto_selection_repository.dart';
import 'package:hiddify/features/app_based_routing/data/auto_selection_repository_provider.dart';
import 'package:hiddify/features/app_based_routing/data/selected_data_provider.dart';
import 'package:hiddify/features/app_based_routing/model/per_app_proxy_mode.dart';
import 'package:hiddify/features/app_based_routing/overview/auto_selection_notifier.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/gemini_route.dart' show museGeminiPerAppList;
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:installed_apps/index.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_based_routing_notifier.g.dart';

@riverpod
class AppBasedRouting extends _$AppBasedRouting with AppLogger {
  StreamSubscription? _includeSubscription;
  StreamSubscription? _excludeSubscription;
  Timer? _timer;
  @override
  Future<void> build() async {
    ref.listen(ConfigOptions.region, (_, _) => _onRegionChanged());
    final phonePkgs = (await InstalledApps.getInstalledApps(false)).map((e) => e.packageName).toSet();
    // 穿云 1.37.0：Gemini 专用分流开着时，「只代理选中的应用」一定带上 Gemini / Google / Play 服务 / Play 商店，
    // 「绕过选中的应用」一定去掉它们（museGeminiPerAppList）；开关变了按最近一次名单重写
    var lastInclude = <String>[], lastExclude = <String>[];
    void writeInclude(List<String> pkgs) {
      lastInclude = pkgs;
      ref.read(Preferences.includeApps.notifier).update(museGeminiPerAppList(AppProxyMode.include, pkgs, on: ref.read(MusePrefs.geminiRoute)));
    }

    void writeExclude(List<String> pkgs) {
      lastExclude = pkgs;
      ref.read(Preferences.excludeApps.notifier).update(museGeminiPerAppList(AppProxyMode.exclude, pkgs, on: ref.read(MusePrefs.geminiRoute)));
    }

    ref.listen<bool>(MusePrefs.geminiRoute, (prev, next) {
      if (prev == next) return;
      writeInclude(lastInclude);
      writeExclude(lastExclude);
    });
    _includeSubscription = ref
        .read(appProxyDataSourceProvider)
        .watchActivePackages(phonePkgs: phonePkgs, mode: AppProxyMode.include)
        .listen(writeInclude);
    _excludeSubscription = ref
        .read(appProxyDataSourceProvider)
        .watchActivePackages(phonePkgs: phonePkgs, mode: AppProxyMode.exclude)
        .listen(writeExclude);

    _timer = Timer.periodic(const Duration(days: 1), (_) async => await _autoSelectionUpdate());
    ref.onDispose(() {
      _includeSubscription?.cancel();
      _excludeSubscription?.cancel();
      _timer?.cancel();
    });
    await _initChuanyunDefaults();
    await _autoSelectionUpdate();
  }

  /// 穿云 first run: per-app proxy on in bypass mode with the built-in domestic-app preset, written out
  /// so the Android side (which reads the saved values) uses them even before the user opens the page.
  Future<void> _initChuanyunDefaults() async {
    if (ref.read(Preferences.cnAppPresetInitialized)) return;
    await ref.read(Preferences.cnAppPresetInitialized.notifier).update(true);
    if (ref.read(Preferences.autoAppsSelectionOffByUser)) return;
    await ref.read(Preferences.perAppProxyEnabled.notifier).update(ref.read(Preferences.perAppProxyEnabled));
    await ref.read(Preferences.perAppProxyMode.notifier).update(ref.read(Preferences.perAppProxyMode));
    final mode = _mode;
    if (mode == AppProxyMode.exclude && _autoFollows) await _loading(() => _applyAutoSelection(AppProxyMode.exclude));
  }

  AppProxyMode? get _mode => ref.read(Preferences.perAppProxyModeInUse);

  bool get _autoOn => ref.read(Preferences.autoAppsSelectionRegion) != null;

  /// Auto selection comes with turning App-based routing on and with a mode change, until the user turns it off.
  bool get _autoFollows =>
      !ref.read(Preferences.autoAppsSelectionOffByUser) && ref.read(ConfigOptions.region) != Region.other;

  /// Turning it on again brings back its mode and list.
  Future<void> setEnabled(bool enabled) async {
    await ref.read(Preferences.perAppProxyEnabled.notifier).update(enabled);
    if (!enabled || !_autoFollows) return;
    await _loading(() => _applyAutoSelection(ref.read(Preferences.perAppProxyMode)));
  }

  /// Each mode keeps its own list. Auto selection moves to the new mode with its own region list.
  Future<void> changeMode(AppProxyMode next) async {
    final current = _mode;
    if (current == next) return;
    await ref.read(Preferences.perAppProxyMode.notifier).update(next);
    if (!_autoFollows) return;
    await _loading(() async {
      if (current != null) await _clearAutoSelection(current);
      await _applyAutoSelection(next);
    });
  }

  Future<void> setAutoSelection(bool enabled) async {
    final mode = _mode;
    if (mode == null) return;
    await ref.read(Preferences.autoAppsSelectionOffByUser.notifier).update(!enabled);
    if (enabled) {
      await _loading(() => _applyAutoSelection(mode));
    } else {
      await _clearAutoSelection(mode);
      ref.read(autoSelectionIssueProvider.notifier).update(null);
    }
  }

  Future<void> updateAutoSelection() async {
    final mode = _mode;
    if (mode != null) await _loading(() => _applyAutoSelection(mode));
  }

  /// 穿云 1.2.1: the list updates by itself (daily, at start-up, and when the page opens and the
  /// last update is older than a day); there is no manual refresh button any more.
  Future<void> refreshIfStale() => _autoSelectionUpdate();

  /// The new region's list isn't applied by itself: auto selection turns off, as with its switch.
  Future<void> _onRegionChanged() async {
    ref.read(autoSelectionIssueProvider.notifier).update(null);
    if (!_autoOn) return;
    // auto apps stay with their mode, also while App-based routing is off
    await _clearAutoSelection(ref.read(Preferences.perAppProxyMode));
  }

  Future<void> _autoSelectionUpdate() async {
    final mode = _mode;
    if (!_autoOn || mode == null) return;
    final lastUpdate = ref.read(Preferences.autoAppsSelectionLastUpdate);
    if (lastUpdate != null && DateTime.now().difference(lastUpdate) < const Duration(days: 1)) return;
    await _loading(() => _applyAutoSelection(mode));
  }

  Future<void> _applyAutoSelection(AppProxyMode mode) async {
    loggy.info('Performing auto selection');
    final region = ref.read(ConfigOptions.region);
    final (list, result) = await ref.read(autoSelectionRepoProvider).getByAppProxyMode(mode: mode, region: region);
    // the region or the mode changed while the list loaded, and that change already settled auto selection
    if (ref.read(ConfigOptions.region) != region || ref.read(Preferences.perAppProxyMode) != mode) return;
    if (result == AutoSelectionResult.success) {
      await ref.read(appProxyDataSourceProvider).applyAutoSelection(autoList: list!, mode: mode);
      await ref.read(Preferences.autoAppsSelectionRegion.notifier).update(region);
      await ref.read(Preferences.autoAppsSelectionLastUpdate.notifier).update(DateTime.now());
    } else if (result == AutoSelectionResult.notFound) {
      // this region has no list for this mode, so auto selection turns off
      await _clearAutoSelection(mode);
    }
    ref.read(autoSelectionIssueProvider.notifier).update(result);
  }

  Future<void> _clearAutoSelection(AppProxyMode mode) async {
    loggy.info('Clearing auto selected');
    await ref.read(appProxyDataSourceProvider).clearAutoSelected(mode: mode);
    await ref.read(Preferences.autoAppsSelectionRegion.notifier).update(null);
  }

  Future<void> _loading(Future<void> Function() operation) =>
      ref.read(autoSelectionLoadingProvider.notifier).doAsync(operation);
}
