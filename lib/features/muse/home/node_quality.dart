// 穿云 1.35.2 节点质量（第 3、4 项）：
//   * 记录：主分组每有一个节点出了新的测速结果（测速时间变了），就记进近 7 天历史（logic/node_history.dart）；
//     事件触发，不轮询；写盘合并成一次（一次性的 2 秒延时，不是周期定时器）。
//   * 首字节：一轮测速结束后，对延迟最低的 [museTtfbTopN] 个节点经本地接口（GET /proxies/{节点}/delay，
//     地址为一个小文件）测一次从请求到应答的时间；打不开的算失败，排序时排到后面。并发跟测速一样（省电时 2 个）。
//   * 质量：排序、换乘、节点失效时选替补都用 [museNodeQualityOf]。
// Part of 穿云 (GPLv3).

import 'dart:async';

import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/power_state.dart';
import 'package:hiddify/features/muse/local_api/local_api_client.dart';
import 'package:hiddify/features/muse/local_api/local_api_providers.dart' show museWebSecretProvider;
import 'package:hiddify/features/muse/logic/latency_cache.dart' show museIsValidDelayMs;
import 'package:hiddify/features/muse/logic/node_history.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart' show museNodeTestStartedProvider;
import 'package:hiddify/features/muse/logic/speed_tools.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 一轮测速后测首字节的节点数（延迟最低的这么多个）
const museTtfbTopN = 24;

/// 近 7 天历史（启动时从偏好读一次，之后在内存里更新）
final museNodeHistoryProvider = StateProvider<MuseNodeHistory>((ref) => MuseNodeHistory.parse(ref.read(MusePrefs.nodeHistory)));

/// 本次运行里测到的首字节（tag → 结果）
final museTtfbProvider = StateProvider<Map<String, MuseTtfb>>((ref) => const {});

/// 首字节测试进行中
final museTtfbRunningProvider = StateProvider<bool>((ref) => false);

/// [e] 的质量（排序 / 选优）
MuseNodeQuality museNodeQualityOf(OutboundInfo e, {required int delay, required MuseNodeHistory history, required Map<String, MuseTtfb> ttfb, DateTime? now}) =>
    museNodeQuality(
      delay: delay,
      valid: museIsValidDelayMs(delay),
      stats: history.stats(e.tag, now ?? DateTime.now()),
      ttfb: ttfb[e.tag],
    );

/// 记录器：在 app.dart 里常驻监听（只在有新测速结果时干活）。
final museNodeHistoryRecorderProvider = Provider<void>((ref) {
  Timer? save;
  ref.listen<AsyncValue<OutboundGroup?>>(proxiesOverviewNotifierProvider, (_, next) {
    final group = next.valueOrNull;
    if (group == null) return;
    final history = ref.read(museNodeHistoryProvider);
    final now = DateTime.now();
    var changed = false;
    for (final e in group.items) {
      if (e.isGroup || !e.hasUrlTestTime()) continue;
      final at = e.urlTestTime.toDateTime().millisecondsSinceEpoch;
      if (at <= 0 || e.urlTestDelay == 0) continue;
      final d = e.urlTestDelay;
      changed |= history.record(e.tag, at: at, delay: museIsValidDelayMs(d) ? d : 0, now: now);
    }
    if (!changed) return;
    ref.read(museNodeHistoryProvider.notifier).state = MuseNodeHistory(history.byTag);
    save?.cancel();
    save = Timer(const Duration(seconds: 2), () {
      try {
        ref.read(MusePrefs.nodeHistory.notifier).update(ref.read(museNodeHistoryProvider).toRaw());
      } catch (_) {}
    });
  }, fireImmediately: true);
  ref.onDispose(() => save?.cancel());
});

/// 选出要测首字节的节点：这轮成功、延迟最低的 [n] 个。
List<String> museTtfbTargets(OutboundGroup group, {int n = museTtfbTopN}) {
  final ok = [
    for (final e in group.items)
      if (!e.isGroup && museIsValidDelayMs(e.urlTestDelay)) e,
  ]..sort((a, b) => a.urlTestDelay.compareTo(b.urlTestDelay));
  return [for (final e in ok.take(n)) e.tag];
}

/// 对 [tags] 测首字节（[probe] 返回毫秒，打不开 = null），最多同时 [pool] 个，结果逐个写回。
Future<Map<String, MuseTtfb>> museRunTtfb(
  List<String> tags,
  Future<int?> Function(String tag) probe, {
  required int pool,
  DateTime Function()? now,
  void Function(String tag, MuseTtfb r)? onResult,
}) async {
  final out = <String, MuseTtfb>{};
  await musePool<String>(tags, (tag) async {
    int? ms;
    try {
      ms = await probe(tag);
    } catch (_) {
      ms = null;
    }
    final r = MuseTtfb(ms: ms != null && ms > 0 ? ms : 0, at: (now ?? DateTime.now)());
    out[tag] = r;
    onResult?.call(tag, r);
  }, size: pool);
  return out;
}

/// 一轮测速结束后测首字节（[testEnded] 由节点页在测速结束时调用；断开时不测）。
Future<void> museTtfbAfterTest(T Function<T>(ProviderListenable<T>) read) async {
  if (!read(serviceRunningProvider) || read(museTtfbRunningProvider)) return;
  final group = read(proxiesOverviewNotifierProvider).valueOrNull;
  if (group == null) return;
  final tags = museTtfbTargets(group);
  if (tags.isEmpty) return;
  read(museTtfbRunningProvider.notifier).state = true;
  final api = MuseLocalApi(port: read(ConfigOptions.clashApiPort), secret: read(museWebSecretProvider));
  try {
    final power = await musePowerState();
    await museRunTtfb(
      tags,
      (tag) => api.proxyDelay(tag, museTtfbUrl, timeoutMs: museTtfbTimeoutMs),
      pool: power.testPool,
      onResult: (tag, r) {
        try {
          read(museTtfbProvider.notifier).state = {...read(museTtfbProvider), tag: r};
        } catch (_) {}
      },
    );
  } finally {
    api.close();
    try {
      read(museTtfbRunningProvider.notifier).state = false;
    } catch (_) {}
  }
}

/// 一轮测速结束（节点页的「测速中」状态清掉）后测首字节。
final museTtfbTriggerProvider = Provider<void>((ref) {
  ref.listen<DateTime?>(museNodeTestStartedProvider, (prev, next) {
    if (prev != null && next == null) unawaited(museTtfbAfterTest(ref.read));
  });
});

/// 断开后首字节结果作废（下次连接、下次测速再测）。
final museTtfbResetProvider = Provider<void>((ref) {
  ref.listen<bool>(serviceRunningProvider, (_, running) {
    if (!running) ref.read(museTtfbProvider.notifier).state = const {};
  });
});
