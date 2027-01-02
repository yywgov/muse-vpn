// 穿云 1.2.3 - 出口检测 (1.3.0: shown on the 首页 出口 IP tile and in 诊断): the IP and region traffic leaves from and whether Google,
// ChatGPT and Netflix work from there. Checked through the local mixed port (so it sees exactly
// what proxied apps see). 1.5.3: results are cached per node / subscription / network.
// 1.35.2 稳定：多源赛跑取 IP（logic/exit_race.dart）、等内核端口可连再测、失败 1/3/6 秒退避最多 3 次（不轮询）、
// 失败保留上次结果并标「未更新·点按重试」、端口不通不直连（显示未连接）、IP 用独立连接先测，服务探测之后再开始、
// 切节点时取消进行中的检测；低电量 / 省电模式下只在用户点按时检测。
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/settings/service_mode_switch.dart' show MuseRead;
import 'package:flutter/widgets.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/logic/exit_change.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/logic/exit_race.dart';
import 'package:hiddify/features/muse/data/power_state.dart';
import 'package:hiddify/features/muse/logic/clock_skew.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class MuseExitResult {
  const MuseExitResult({
    this.info,
    this.infoFailed = false,
    this.google = MuseServiceState.checking,
    this.chatGpt = MuseServiceState.checking,
    this.netflix = MuseServiceState.checking,
    this.refreshing = false,
    this.node,
    this.stale = false,
    this.offline = false,
  });

  /// 1.35.2：这次没查到，屏幕上是上次的结果（标「未更新·点按重试」）
  final bool stale;

  /// 1.35.2：内核端口不通（不直连去查，显示「未连接」）
  final bool offline;

  /// 1.20.1 M7：这条结果测的是哪个节点（选中的节点 tag；null = 未知，旧数据）。首页地图只采用当前节点的实测，
  /// 换节点后约 2 秒内仍显示的旧结果不会让地图停在旧国家。
  final String? node;

  final MuseExitInfo? info;
  final bool infoFailed;
  final MuseServiceState google;
  final MuseServiceState chatGpt;
  final MuseServiceState netflix;

  /// 1.5.3: a check is running while the last result stays on screen
  final bool refreshing;

  bool get busy =>
      refreshing ||
      (info == null && !infoFailed) ||
      google == MuseServiceState.checking ||
      chatGpt == MuseServiceState.checking ||
      netflix == MuseServiceState.checking;

  MuseExitResult copyWith({
    MuseExitInfo? info,
    bool clearInfo = false,
    bool? infoFailed,
    MuseServiceState? google,
    MuseServiceState? chatGpt,
    MuseServiceState? netflix,
    bool? refreshing,
    String? node,
    bool? stale,
    bool? offline,
  }) => MuseExitResult(
    node: node ?? this.node,
    stale: stale ?? this.stale,
    offline: offline ?? this.offline,
    info: clearInfo ? null : (info ?? this.info),
    infoFailed: infoFailed ?? this.infoFailed,
    google: google ?? this.google,
    chatGpt: chatGpt ?? this.chatGpt,
    netflix: netflix ?? this.netflix,
    refreshing: refreshing ?? this.refreshing,
  );

  static MuseExitResult fromCached(MuseExitCached c, {bool refreshing = false, String? node}) => MuseExitResult(
    node: node,
    info: MuseExitInfo(ip: c.ip, country: c.country),
    google: c.google,
    chatGpt: c.chatGpt,
    netflix: c.netflix,
    refreshing: refreshing,
  );
}

/// 1.20.1 M7：地图该用的实测地区——结果测的就是当前选中的节点（[current]）才用，否则 null（按节点名取景）。
/// 结果没记节点（旧数据、测试）时照用。
String? museExitRegionFor(MuseExitResult? r, String? current) {
  final country = r?.info?.country;
  if (country == null || country.isEmpty) return null;
  final n = r!.node;
  if (n == null || n.isEmpty || current == null || current.isEmpty) return country;
  return n == current ? country : null;
}

/// 1.35.2：检测走的网络（测试可替换）：端口能否连上、经 127.0.0.1:port 的一组独立连接。
abstract class MuseExitNet {
  Future<bool> portOpen(int port);

  /// 一组新连接（经本地代理端口）；用完 [MuseExitSession.close]。
  MuseExitSession open(int port);
}

abstract class MuseExitSession {
  /// (状态码, 正文)；没回应 = null。
  Future<(int, String)?> get(String url, {bool readBody = true});

  void close();
}

class _HttpExitNet implements MuseExitNet {
  const _HttpExitNet();

  @override
  Future<bool> portOpen(int port) async {
    if (port <= 0) return false;
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(seconds: 1));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  MuseExitSession open(int port) => _HttpExitSession(port);
}

class _HttpExitSession implements MuseExitSession {
  _HttpExitSession(int port)
    : _client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8)
        ..idleTimeout = const Duration(seconds: 2)
        ..userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'
        // 只经本地代理端口（规则模式下这些地址也固定走节点，见 museApplyExitCheckRule）；不直连
        ..findProxy = ((_) => 'PROXY 127.0.0.1:$port');

  final HttpClient _client;
  bool _closed = false;

  @override
  Future<(int, String)?> get(String url, {bool readBody = true}) async {
    if (_closed) return null;
    try {
      final req = await _client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 8));
      req.followRedirects = true;
      req.maxRedirects = 5;
      final res = await req.close().timeout(const Duration(seconds: 8));
      // 1.35.2：顺手记下服务器时间（Date 头），用来提醒手机时间不准；不额外发请求
      museNoteServerDate(res.headers.value(HttpHeaders.dateHeader));
      if (!readBody) {
        unawaited(res.drain<void>().catchError((_) {}));
        return (res.statusCode, '');
      }
      final body = await res
          .transform(utf8.decoder)
          .fold<String>('', (a, b) => a.length > 8192 ? a : a + b)
          .timeout(const Duration(seconds: 8));
      return (res.statusCode, body);
    } catch (_) {
      return null;
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }
}

/// 1.5.3: 出口 results are kept per (subscription, node, route mode, network) and shown at once;
/// asked again only when that key changes, the result is older than [museExitMaxAge], the
/// connection was (re)started, or the user taps 刷新. The old value stays while checking.
/// 1.35.2: see the file header (race, wait for the port, backoff, keep the last result, cancel).
class MuseExitNotifier extends StateNotifier<MuseExitResult?> {
  MuseExitNotifier(
    this._port, {
    String Function()? keyBase,
    Future<String> Function()? network,
    String Function()? loadCache,
    void Function(String raw)? saveCache,
    DateTime Function()? now,
    String Function()? nodeOf,
    Future<MuseExitResult> Function(MuseExitResult start, void Function(MuseExitResult Function(MuseExitResult)) set)? fetch,
    MuseExitNet? net,
    Future<void> Function(Duration)? sleep,
    this.onInfo,
  }) : _keyBase = keyBase ?? (() => ''),
       _network = network ?? museLocalNetwork,
       _loadCache = loadCache ?? (() => ''),
       _saveCache = saveCache ?? ((_) {}),
       _now = now ?? DateTime.now,
       _nodeOf = nodeOf ?? (() => ''),
       _fetchOverride = fetch,
       _net = net ?? const _HttpExitNet(),
       _sleep = sleep,
       super(null);

  final int Function() _port;
  final String Function() _keyBase;
  final Future<String> Function() _network;
  final String Function() _loadCache;
  final void Function(String raw) _saveCache;
  final DateTime Function() _now;
  final String Function() _nodeOf;
  final Future<MuseExitResult> Function(MuseExitResult start, void Function(MuseExitResult Function(MuseExitResult)) set)?
  _fetchOverride;
  final MuseExitNet _net;
  final Future<void> Function(Duration)? _sleep;

  /// 1.45.0 ④：拿到出口 IP 时（新查到的，或当前 key 仍新鲜的缓存）告诉外面，用来比对出口有没有变。
  final void Function(MuseExitInfo info)? onInfo;
  int _run = 0;
  Future<void>? _inFlight;
  String? _inFlightKey;
  MuseExitCancel? _cancel;

  /// 测试用：IP 赛跑一共试了几次（首次 + 重试）
  @visibleForTesting
  int debugIpAttempts = 0;

  void clear() {
    cancelRunning();
    state = null;
  }

  /// 1.35.2：切节点 / 断开：进行中的检测作废（连接关掉、结果丢弃），屏幕上的结果留着。
  void cancelRunning() {
    _run++;
    _cancel?.cancel();
    _cancel = null;
    _inFlight = null;
    _inFlightKey = null;
    final s = state;
    if (mounted && s != null && s.refreshing) state = s.copyWith(refreshing: false);
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<String> _key() async {
    String net;
    try {
      net = await _network().timeout(const Duration(seconds: 2));
    } catch (_) {
      net = '';
    }
    return '${_keyBase()}\u0001$net';
  }

  /// Shows the saved result for the current key at once (no request).
  Future<void> showCached() async {
    final key = await _key();
    final c = MuseExitCache.parse(_loadCache()).of(key);
    if (c != null && mounted && (state == null || !state!.refreshing)) state = MuseExitResult.fromCached(c, node: _nodeOf());
  }

  /// Checks only when nothing fresh is saved for the current key ([force]: always).
  Future<void> ensure({bool force = false}) async {
    final key = await _key();
    if (!mounted) return;
    final c = MuseExitCache.parse(_loadCache()).of(key);
    if (!force && c != null && c.freshAt(_now())) {
      if (_inFlightKey != key) {
        state = MuseExitResult.fromCached(c, node: _nodeOf());
        onInfo?.call(MuseExitInfo(ip: c.ip, country: c.country));
      }
      return;
    }
    if (_inFlight != null && _inFlightKey == key) return _inFlight;
    final f = _check(key, c);
    _inFlight = f;
    _inFlightKey = key;
    try {
      await f;
    } finally {
      if (identical(_inFlight, f)) {
        _inFlight = null;
        _inFlightKey = null;
      }
    }
  }

  /// 刷新: always asks again (the old value stays on screen meanwhile).
  Future<void> check() => ensure(force: true);

  Future<void> _check(String key, MuseExitCached? cached) async {
    // 1.35.2：上一轮还在跑（换了 key）：作废它，连接关掉
    _cancel?.cancel();
    final cancel = _cancel = MuseExitCancel();
    final run = ++_run;
    final node = _nodeOf();
    // keep showing what we have (this key's saved result, else the last one on screen)
    final shown = cached != null ? MuseExitResult.fromCached(cached, node: node) : state;
    state = shown == null || shown.info == null
        ? const MuseExitResult(refreshing: true)
        : shown.copyWith(refreshing: true, infoFailed: false, offline: false);
    void set(MuseExitResult Function(MuseExitResult s) f) {
      final s = state;
      if (run == _run && mounted && s != null) state = f(s);
    }

    final MuseExitResult got;
    try {
      got = await (_fetchOverride ?? (start, set) => _fetch(start, set, cancel))(state!, set);
    } catch (_) {
      set((s) => s.copyWith(refreshing: false));
      return;
    }
    if (run != _run || !mounted || cancel.cancelled) return;
    if (identical(_cancel, cancel)) _cancel = null;
    state = got.copyWith(refreshing: false, node: node);
    final info = got.info;
    if (info != null && !got.infoFailed && !got.stale) {
      onInfo?.call(info);
      final next = MuseExitCache.parse(_loadCache()).put(
        MuseExitCached(
          key: key,
          ip: info.ip,
          country: info.country,
          at: _now(),
          google: got.google,
          chatGpt: got.chatGpt,
          netflix: got.netflix,
        ),
      );
      _saveCache(next.toRaw());
    }
  }

  Future<MuseExitResult> _fetch(
    MuseExitResult start,
    void Function(MuseExitResult Function(MuseExitResult)) set,
    MuseExitCancel cancel,
  ) async {
    var result = start;
    void upd(MuseExitResult Function(MuseExitResult s) f) {
      result = f(result);
      set(f);
    }

    final port = _port();
    // 1. 等内核端口可连（刚连上时可能还没开）；不通就不查、不直连：显示未连接
    final ready = await museWaitForPort(() => _net.portOpen(port), sleep: _sleep, cancel: cancel);
    if (cancel.cancelled) return result;
    if (!ready) {
      upd(
        (s) => s.copyWith(
          offline: true,
          infoFailed: true,
          stale: s.info != null,
          google: MuseServiceState.failed,
          chatGpt: MuseServiceState.failed,
          netflix: MuseServiceState.failed,
        ),
      );
      return result;
    }
    upd((s) => s.copyWith(offline: false));

    // 2. 出口 IP：每次一组独立的新连接，多源赛跑；失败按 1、3、6 秒退避，最多再试 3 次
    final info = await museExitIpWithRetry(
      () async {
        debugIpAttempts++;
        final session = _net.open(port);
        cancel.onCancel(session.close);
        try {
          return await museRaceExitIp((u) => session.get(u), cancel: cancel);
        } finally {
          session.close();
        }
      },
      sleep: _sleep,
      cancel: cancel,
    );
    if (cancel.cancelled) return result;
    upd(
      (s) => info == null
          // 没查到：上次的结果留着，标「未更新」
          ? s.copyWith(infoFailed: true, stale: s.info != null)
          : s.copyWith(info: info, infoFailed: false, stale: false),
    );

    // 3. IP 之后才开始服务探测（另一组连接，不和 IP 抢）
    final svc = _net.open(port);
    cancel.onCancel(svc.close);
    try {
      await Future.wait([
        () async {
          final r = await svc.get('https://www.google.com/generate_204', readBody: false);
          if (!cancel.cancelled) upd((s) => s.copyWith(google: museGoogleVerdict(r?.$1)));
        }(),
        () async {
          final r = await svc.get('https://api.openai.com/compliance/cookie_requirements');
          if (!cancel.cancelled) upd((s) => s.copyWith(chatGpt: museChatGptVerdict(r?.$1, r?.$2 ?? '')));
        }(),
        () async {
          final results = await Future.wait([
            svc.get('https://www.netflix.com/title/70143836', readBody: false),
            svc.get('https://www.netflix.com/title/81280792', readBody: false),
          ]);
          if (!cancel.cancelled) upd((s) => s.copyWith(netflix: museNetflixVerdict(results[0]?.$1, results[1]?.$1)));
        }(),
      ]);
    } finally {
      svc.close();
    }
    return result;
  }
}

/// 1.5.3: the local network for the cache key (addresses of the real interfaces).
Future<String> museLocalNetwork() async {
  final ifs = await NetworkInterface.list(includeLoopback: false, includeLinkLocal: false);
  return museNetworkFingerprint([
    for (final i in ifs)
      for (final a in i.addresses) (i.name, a.address),
  ]);
}

final museExitProvider = StateNotifierProvider<MuseExitNotifier, MuseExitResult?>((ref) {
  final notifier = MuseExitNotifier(
    () => museEffectiveMixedPort(ref.read),
    keyBase: () => museExitKey(
      profileId: ref.read(activeProfileProvider).valueOrNull?.id ?? '',
      node: ref.read(proxiesOverviewNotifierProvider).valueOrNull?.selected ?? '',
      routeMode: '${ref.read(ConfigOptions.museRouteMode)}',
      network: '',
    ),
    nodeOf: () => ref.read(proxiesOverviewNotifierProvider).valueOrNull?.selected ?? '',
    loadCache: () => ref.read(MusePrefs.exitCache),
    saveCache: (raw) => ref.read(MusePrefs.exitCache.notifier).update(raw),
    onInfo: (info) => museExitChangeOnInfo(ref, info),
  );
  Timer? pending;
  bool on() => ref.read(serviceRunningProvider) && ref.read(Preferences.museExitCheck);
  void schedule(Duration after, {bool force = false}) {
    pending?.cancel();
    pending = Timer(after, () async {
      if (!on()) return;
      // 1.35.2：低电量 / 省电模式：不自动检测，只在用户点按时做
      final power = await musePowerState();
      if (!power.autoExitCheck || !on()) return;
      unawaited(notifier.ensure(force: force).catchError((_) {}));
    });
  }

  ref.listen<bool>(serviceRunningProvider, (_, running) {
    if (running) {
      // 1.45.0 ④：连接后比对一次出口 IP
      ref.read(museExitChangeGateProvider).arm(MuseExitChangeTrigger.connect, DateTime.now());
      // the saved result at once; a fresh check once the first url test / routes are set up
      if (ref.read(Preferences.museExitCheck)) unawaited(notifier.showCached().catchError((_) {}));
      // 1.35.2：不再固定等 3 秒；检测自己等内核端口可连再发请求
      schedule(const Duration(milliseconds: 300), force: true);
    } else {
      pending?.cancel();
      notifier.clear();
    }
  }, fireImmediately: true);
  // node / subscription / route mode changed: the saved result for the new key, else a check
  ref.listen<String?>(proxiesOverviewNotifierProvider.select((g) => g.valueOrNull?.selected), (prev, next) {
    if (prev != null && next != null && prev != next) {
      // 1.35.2：切节点：旧节点上进行中的检测立即作废（连接关掉、结果丢弃）
      notifier.cancelRunning();
      ref.read(museExitChangeGateProvider).arm(MuseExitChangeTrigger.node, DateTime.now());
      schedule(const Duration(seconds: 1));
    }
  });
  ref.listen<String?>(activeProfileProvider.select((p) => p.valueOrNull?.id), (prev, next) {
    if (prev != next) schedule(const Duration(seconds: 3));
  });
  ref.listen(ConfigOptions.museRouteMode, (_, _) => schedule(const Duration(seconds: 3)));
  ref.listen<bool>(Preferences.museExitCheck, (_, enabled) {
    if (enabled) {
      schedule(const Duration(milliseconds: 100));
    } else {
      pending?.cancel();
      notifier.clear();
    }
  });
  // back in front (maybe on another network) and every 10 min while shown: only when stale
  AppLifecycleListener? life;
  var resumed = true;
  try {
    life = AppLifecycleListener(
      onResume: () {
        resumed = true;
        schedule(const Duration(milliseconds: 500));
      },
      onPause: () => resumed = false,
    );
  } catch (_) {}
  final periodic = Timer.periodic(museExitMaxAge, (_) {
    if (resumed) schedule(Duration.zero);
  });
  ref.onDispose(() {
    pending?.cancel();
    periodic.cancel();
    life?.dispose();
  });
  return notifier;
});

/// 1.45.0 ④ 出口 IP 变化提示的比对闸门（连接 / 切换节点 / 切换场景时 arm；不计时、不轮询）。
final museExitChangeGateProvider = Provider<MuseExitChangeGate>((ref) => MuseExitChangeGate());

/// 1.45.0 ④：切换场景后比对一次出口（场景页调用）；出口检测开着时顺带查一次。
void museExitChangeArmScene(MuseRead read) {
  read(museExitChangeGateProvider).arm(MuseExitChangeTrigger.scene, DateTime.now());
  if (read(serviceRunningProvider) && read(Preferences.museExitCheck)) {
    unawaited(Future<void>.delayed(const Duration(seconds: 3), () => read(museExitProvider.notifier).ensure(force: true)).catchError((_) {}));
  }
}

/// 出口检测拿到 IP：有待比对的事件就和上次记下的比，变了提示一次。
void museExitChangeOnInfo(Ref ref, MuseExitInfo info) {
  try {
    final r = ref.read(museExitChangeGateProvider).take(
      ip: info.ip,
      last: ref.read(MusePrefs.lastExitIp),
      now: DateTime.now(),
      country: info.country.isEmpty ? '' : museCountryLabel(info.country),
      enabled: ref.read(MusePrefs.exitChangeHint),
    );
    if (r.remember != null) unawaited(ref.read(MusePrefs.lastExitIp.notifier).update(r.remember!));
    if (r.message != null) ref.read(inAppNotificationControllerProvider).showInfoToast(r.message!);
  } catch (_) {}
}
