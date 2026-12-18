// 穿云 1.35.2 第二批 #5 - 新用户三步可用：导入成功后直接给「测速并选最快」，测完一键「连接」。
// 导入（第 1 下）→ 测速并选最快（第 2 下）→ 连接（第 3 下）。新用户从引导 / 首页空状态导入后自动弹出，
// 其他导入在成功提示条上给同一入口。测速只在点按时跑一次（logic/first_fastest.dart），进度条是确定进度，无无限动画。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/go_router/go_router_notifier.dart' show rootNavKey;
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/power_state.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/logic/first_fastest.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart';
import 'package:hiddify/features/muse/logic/speed_tools.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 对话框要用到的动作（测试里换成假的）。
class MuseFastestDeps {
  const MuseFastestDeps({
    required this.loadConfig,
    required this.probe,
    required this.remember,
    required this.connect,
    this.concurrency = museTestPoolSize,
  });

  /// 当前订阅已保存的配置（sing-box JSON）。
  final Future<String> Function() loadConfig;

  /// 一个节点的握手毫秒数；不通 / 超时返回 null。
  final Future<int?> Function(MuseProbeTarget target) probe;

  /// 把最快的节点记成这个订阅的「上次选择」（连接时换上）。
  final Future<void> Function(String tag) remember;

  /// 连接。
  final Future<void> Function() connect;

  /// 同时量几个（省电时 2）。
  final int concurrency;
}

/// 连接前量一个节点：TCP 握手（含域名解析）用了多少毫秒；不通返回 null。
Future<int?> museTcpProbe(MuseProbeTarget t, {Duration timeout = museFirstProbeTimeout}) async {
  final sw = Stopwatch()..start();
  try {
    final s = await Socket.connect(t.host, t.port, timeout: timeout);
    final ms = sw.elapsedMilliseconds;
    s.destroy();
    return ms;
  } catch (_) {
    return null;
  }
}

/// 从 Riverpod 容器取真实动作。
MuseFastestDeps museFastestDepsOf(ProviderContainer c) => MuseFastestDeps(
  loadConfig: () async {
    final profile = await c.read(activeProfileProvider.future);
    if (profile == null) return '';
    final repo = await c.read(profileRepositoryProvider.future);
    return repo.getRawConfig(profile.id).getOrElse((_) => '').run();
  },
  probe: museTcpProbe,
  remember: (tag) async {
    final profile = await c.read(activeProfileProvider.future);
    if (profile == null) return;
    final raw = c.read(Preferences.museLastNodes);
    await c.read(Preferences.museLastNodes.notifier).update(museRememberNode(raw, profile.id, tag));
  },
  connect: () async {
    if (c.read(serviceRunningProvider)) return;
    await c.read(connectionNotifierProvider.notifier).toggleConnection();
  },
  concurrency: (c.read(museLowPowerProvider).valueOrNull ?? false) ? 2 : museTestPoolSize,
);

/// 量完的结果。
typedef MuseFastestResult = ({int total, int ok, String? best, int? bestMs});

/// 跑一次「测速并选最快」：量、挑最快、记住。从不抛错。
Future<MuseFastestResult> museRunFastest(MuseFastestDeps deps, {void Function(int done, int total)? onProgress}) async {
  final String raw;
  try {
    raw = await deps.loadConfig();
  } catch (_) {
    return (total: 0, ok: 0, best: null, bestMs: null);
  }
  final targets = museProbeTargets(raw);
  final ms = <String, int>{};
  var done = 0;
  onProgress?.call(0, targets.length);
  await musePool<MuseProbeTarget>(targets, (t) async {
    try {
      final v = await deps.probe(t);
      if (v != null) ms[t.tag] = v;
    } finally {
      done++;
      onProgress?.call(done, targets.length);
    }
  }, size: deps.concurrency);
  final best = museFastestPick(targets, ms);
  if (best != null) {
    try {
      await deps.remember(best);
    } catch (_) {}
  }
  return (total: targets.length, ok: ms.length, best: best, bestMs: best == null ? null : ms[best]);
}

/// 导入成功提示条上的「测速并选最快」（打开同一个对话框；没有可用的界面就什么都不做）。
ToastAction museFastestToastAction() => (
  label: '测速并选最快',
  onPressed: () {
    final ctx = rootNavKey.currentContext;
    if (ctx != null && ctx.mounted) unawaited(museShowFastestDialog(ctx));
  },
);

/// 「订阅已添加」：测速并选最快 → 连接。[deps] 不给时用 [context] 所在的 Riverpod 容器。
Future<void> museShowFastestDialog(BuildContext context, {MuseFastestDeps? deps}) {
  final d = deps ?? museFastestDepsOf(ProviderScope.containerOf(context, listen: false));
  return showMuseDialog<void>(context: context, builder: (_) => MuseFastestDialog(deps: d));
}

enum _Stage { ready, testing, done }

class MuseFastestDialog extends StatefulWidget {
  const MuseFastestDialog({super.key, required this.deps});

  final MuseFastestDeps deps;

  @override
  State<MuseFastestDialog> createState() => _MuseFastestDialogState();
}

class _MuseFastestDialogState extends State<MuseFastestDialog> {
  var _stage = _Stage.ready;
  var _done = 0;
  var _total = 0;
  MuseFastestResult? _result;

  Future<void> _test() async {
    setState(() => _stage = _Stage.testing);
    final r = await museRunFastest(
      widget.deps,
      onProgress: (done, total) {
        if (mounted) {
          setState(() {
            _done = done;
            _total = total;
          });
        }
      },
    );
    if (mounted) {
      setState(() {
        _result = r;
        _stage = _Stage.done;
      });
    }
  }

  void _connect() {
    Navigator.of(context).pop();
    unawaited(widget.deps.connect());
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final Widget content = switch (_stage) {
      _Stage.ready => const Text('先给节点测个速，自动选最快的；之后点「连接」就能用。以后在首页点按大按钮即可连接或断开。'),
      _Stage.testing => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(museFastestProgress(_done, _total), key: const ValueKey('fastest_progress')),
          const SizedBox(height: 12),
          // 确定进度（量完一个前进一格），不是无限转圈
          LinearProgressIndicator(value: _total == 0 ? 0 : _done / _total),
        ],
      ),
      _Stage.done => Text(
        museFastestSummary(total: r!.total, ok: r.ok, best: r.best, bestMs: r.bestMs),
        key: const ValueKey('fastest_summary'),
      ),
    };
    return AlertDialog(
      key: const ValueKey('guide_connect_dialog'),
      title: const Text('订阅已添加'),
      content: Semantics(liveRegion: true, child: content),
      actions: [
        TextButton(key: const ValueKey('guide_connect_later'), onPressed: () => Navigator.of(context).pop(), child: const Text('稍后')),
        if (_stage == _Stage.ready)
          TextButton(key: const ValueKey('guide_connect_direct'), onPressed: _connect, child: const Text('直接连接')),
        if (_stage == _Stage.done)
          FilledButton(key: const ValueKey('guide_connect_now'), onPressed: _connect, child: const Text('连接'))
        else
          FilledButton(
            key: const ValueKey('guide_fastest'),
            onPressed: _stage == _Stage.ready ? _test : null,
            child: const Text('测速并选最快'),
          ),
      ],
    );
  }
}
