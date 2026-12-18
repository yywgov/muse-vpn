// 穿云 - shared bits for the Shadowrocket-style screens.
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:flutter/scheduler.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/chuanyun_platform.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

DateTime? _connectedSince;

/// When the current connection came up (null while not connected).
/// On Android the VPN service records the real start time natively, so the 首页 timer
/// survives backgrounding, engine re-creation and process restarts; elsewhere it counts
/// from the moment the app saw the tunnel up. A transient non-connected state (e.g. the
/// status stream re-subscribing on resume) does not reset it — only a real Disconnected.
final museConnectedSinceProvider = FutureProvider<DateTime?>((ref) async {
  final status = ref.watch(connectionNotifierProvider.select((s) => s.valueOrNull));
  if (status is Disconnected) {
    _connectedSince = null;
    return null;
  }
  if (status is! Connected) return _connectedSince; // loading / switching: keep what we had
  final millis = await ChuanyunPlatform.connectedSince();
  if (millis != null && millis > 0) {
    _connectedSince = DateTime.fromMillisecondsSinceEpoch(millis);
  }
  return _connectedSince ??= DateTime.now();
});

String museFormatDuration(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  return '${two(h)}:${two(m)}:${two(s)}';
}

/// Short protocol label for a sing-box outbound type.
/// 1.2.9: the core reports a node whose config sing-box could not start as
/// `Invalid initialize outbound/vless[tag]: <reason>` in place of its type.
bool museIsInvalidNodeType(String type) {
  final t = type.toLowerCase();
  return t.startsWith('invalid') || t.startsWith(museUnsupportedTypePrefix);
}

/// 1.7.0 M3-4: 兼容内核 lists a subscription node it cannot run as `unsupported:<protocol>`
/// (kept in the subscription, shown greyed out, never dropped).
const museUnsupportedTypePrefix = 'unsupported:';

/// The protocol of a node 兼容内核 cannot run ('' for any other node).
String museUnsupportedProtocol(String type) {
  final t = type.trim();
  if (!t.toLowerCase().startsWith(museUnsupportedTypePrefix)) return '';
  final p = t.substring(museUnsupportedTypePrefix.length).trim();
  return p.isEmpty ? '未知' : p;
}

/// The core's full error for an invalid node (without the "Invalid" prefix), for the detail sheet.
String museInvalidNodeError(String type) {
  final t = type.trim();
  if (!museIsInvalidNodeType(t)) return '';
  final unsupported = museUnsupportedProtocol(t);
  if (unsupported.isNotEmpty) return '兼容内核不支持此节点的协议（$unsupported），节点仍保留在订阅里；切换到标准内核可使用。';
  final rest = t.substring('invalid'.length).trim();
  return rest.isEmpty ? '未知错误' : rest;
}

/// Short Chinese reason for an invalid node, e.g. 「ECH 参数」.
String museInvalidNodeReason(String type) {
  if (museUnsupportedProtocol(type).isNotEmpty) return '兼容内核不支持 ${museUnsupportedProtocol(type)}';
  final error = museInvalidNodeError(type);
  // the cause is after the last "]: " (the part before names the outbound and its tag)
  final idx = error.lastIndexOf(']: ');
  final e = (idx >= 0 ? error.substring(idx + 3) : error).toLowerCase();
  if (e.contains('ech')) return 'ECH 参数';
  if (e.contains('utls') || e.contains('fingerprint')) return '指纹 fp';
  if (e.contains('reality')) return 'Reality 参数';
  if (e.contains('xhttp') || e.contains('splithttp')) return 'XHTTP 传输';
  if (e.contains('not included in this build')) return '协议不受支持';
  if (e.contains('transport')) return '传输方式';
  if (e.contains('encryption')) return '加密方式';
  if (e.contains('packet encoding')) return '包编码';
  if (e.contains('flow')) return 'flow 参数';
  if (e.contains('uuid')) return 'UUID';
  if (e.contains('alpn')) return 'ALPN';
  if (e.contains('certificate') || e.contains('pem')) return '证书';
  if (e.contains('password') || e.contains('method') || e.contains('cipher')) return '密码或加密方式';
  if (e.contains('port')) return '端口';
  if (e.contains('server') || e.contains('address')) return '服务器地址';
  return '参数不受支持';
}

/// Node subtitle for an invalid node: 「节点配置不兼容：ECH 参数」.
String museInvalidNodeSubtitle(String type) => museUnsupportedProtocol(type).isNotEmpty
    ? '当前内核不支持：${museUnsupportedProtocol(type)}'
    : '节点配置不兼容：${museInvalidNodeReason(type)}';

String museProtocolLabel(String type, {bool isGroup = false}) {
  final t = type.toLowerCase();
  if (!isGroup && museIsInvalidNodeType(t)) return '不兼容';
  return switch (t) {
    'vless' => 'VLESS',
    'vmess' => 'VMess',
    'trojan' => 'Trojan',
    'shadowsocks' || 'ss' => 'SS',
    'shadowsocksr' || 'ssr' => 'SSR',
    'hysteria2' || 'hy2' => 'Hy2',
    'hysteria' => 'Hy',
    'tuic' => 'TUIC',
    'wireguard' => 'WG',
    'anytls' => 'AnyTLS',
    'shadowtls' => 'ShadowTLS',
    'ssh' => 'SSH',
    'socks' => 'SOCKS',
    'http' => 'HTTP',
    'direct' => '直连',
    'block' || 'reject' => '拦截',
    'fallback' => '故障切换',
    'urltest' || 'url-test' => '自动最快',
    'selector' || 'select' => '手动选择',
    'loadbalance' || 'load-balance' || 'balancer' || 'round-robin' => '负载均衡',
    _ when isGroup => '分组',
    _ => type.isEmpty ? '?' : type.toUpperCase(),
  };
}

class MuseProtocolChip extends StatelessWidget {
  const MuseProtocolChip(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 44),
      padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s8, vertical: MuseSpace.s4),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: MuseRadius.smallAll),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Full protocol name for node subtitles.
String museProtocolName(String type, {bool isGroup = false}) {
  final t = type.toLowerCase();
  return switch (t) {
    'vless' => 'VLESS',
    'vmess' => 'VMess',
    'trojan' => 'Trojan',
    'shadowsocks' || 'ss' => 'Shadowsocks',
    'shadowsocksr' || 'ssr' => 'ShadowsocksR',
    'hysteria2' || 'hy2' => 'Hysteria2',
    'hysteria' => 'Hysteria',
    'tuic' => 'TUIC',
    'wireguard' => 'WireGuard',
    'anytls' => 'AnyTLS',
    'shadowtls' => 'ShadowTLS',
    _ => museProtocolLabel(type, isGroup: isGroup),
  };
}

/// 1.5.3: the short protocol tag on a node row (VLESS, HY2, SS…).
String museProtocolShort(String type) => switch (museProtocolName(type)) {
  'Shadowsocks' => 'SS',
  'ShadowsocksR' => 'SSR',
  'Hysteria2' => 'HY2',
  'Hysteria' => 'HY',
  'WireGuard' => 'WG',
  final n => n,
};

/// 1.5.0 #187: a subscription link shown with its secret parts hidden until the eye is tapped.
class MuseMaskedUrl extends StatefulWidget {
  const MuseMaskedUrl({super.key, required this.url, required this.masked, this.style});

  final String url;

  /// the link with its token hidden (from museMaskSubUrl)
  final String masked;
  final TextStyle? style;

  @override
  State<MuseMaskedUrl> createState() => _MuseMaskedUrlState();
}

class _MuseMaskedUrlState extends State<MuseMaskedUrl> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: _shown
            ? SelectableText(widget.url, key: const ValueKey('masked_url_full'), style: widget.style)
            : Text(widget.masked, key: const ValueKey('masked_url_hidden'), style: widget.style),
      ),
      IconButton(
        key: const ValueKey('masked_url_toggle'),
        tooltip: museZh(_shown ? '隐藏' : '显示完整链接'),
        iconSize: MuseIconSize.small,
        visualDensity: VisualDensity.compact,
        icon: Icon(_shown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
        onPressed: () => setState(() => _shown = !_shown),
      ),
    ],
  );
}

/// 1.23.0 P2 / P1：滚动边缘渐隐。可滚动内容进入固定栏（顶部）或底栏（底部）时，不再硬切：
/// 在边缘铺一条页面底色 α 1 → 0 的渐变（顶部 [top] = 16、底部 [bottom] = 24）。
/// 只在内容「滚离边缘」时出现：渐变的不透明度跟着离边缘的距离走（0 → [top] 像素内从 0 到 1），
/// 不用动画控制器，手指停下就停下，动效档位与系统「移除动画」都不受影响（没有动画可移除）。
/// 只听 depth 0 的滚动；渐变层不接收点按；不重建 [child]。
class MuseScrollEdge extends StatefulWidget {
  const MuseScrollEdge({
    super.key,
    required this.child,
    this.top = MuseScrollEdge.topExtent,
    this.bottom = MuseScrollEdge.bottomExtent,
    this.bottomInset = 0,
    this.color,
  });

  /// 顶部渐隐高度
  static const topExtent = 16.0;

  /// 底部渐隐高度
  static const bottomExtent = 24.0;

  final Widget child;

  /// 顶部渐隐高度（0 = 不要）
  final double top;

  /// 底部渐隐高度（0 = 不要）
  final double bottom;

  /// 底部渐隐离可滚动区域下沿多高（例如悬浮底栏的高度：渐隐落在底栏顶边上）
  final double bottomInset;

  /// 渐隐用的底色，默认页面底色
  final Color? color;

  @override
  State<MuseScrollEdge> createState() => MuseScrollEdgeState();
}

class MuseScrollEdgeState extends State<MuseScrollEdge> {
  final _before = ValueNotifier<double>(0);
  final _after = ValueNotifier<double>(0);

  /// 顶部渐隐当前不透明度（测试用）
  double get topOpacity => widget.top <= 0 ? 0 : (_before.value / widget.top).clamp(0.0, 1.0);

  /// 底部渐隐当前不透明度（测试用）
  double get bottomOpacity => widget.bottom <= 0 ? 0 : (_after.value / widget.bottom).clamp(0.0, 1.0);

  bool _onMetrics(ScrollMetrics m, int depth) {
    if (depth != 0 || m.axis != Axis.vertical) return false;
    final before = m.extentBefore;
    final after = m.extentAfter;
    // 布局中（内容尺寸变化时）发出的通知：等这一帧画完再更新，不在帧中途要求重建
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks || phase == SchedulerPhase.midFrameMicrotasks) {
      if (!_pending) {
        _pending = true;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _pending = false;
          if (!mounted) return;
          _before.value = _lastBefore;
          _after.value = _lastAfter;
        });
      }
      _lastBefore = before;
      _lastAfter = after;
      return false;
    }
    _before.value = before;
    _after.value = after;
    return false;
  }

  bool _pending = false;
  double _lastBefore = 0;
  double _lastAfter = 0;

  @override
  void dispose() {
    _before.dispose();
    _after.dispose();
    super.dispose();
  }

  Widget _fade(ValueNotifier<double> v, double extent, {required bool top}) {
    final base = widget.color ?? MuseSurface.page.color(Theme.of(context).colorScheme);
    return Positioned(
      left: 0,
      right: 0,
      top: top ? 0 : null,
      bottom: top ? null : widget.bottomInset,
      height: extent,
      child: IgnorePointer(
        child: ValueListenableBuilder<double>(
          valueListenable: v,
          builder: (context, d, _) {
            final o = (d / extent).clamp(0.0, 1.0);
            if (o == 0) return const SizedBox.shrink();
            return DecoratedBox(
              key: ValueKey(top ? 'muse_scroll_edge_top' : 'muse_scroll_edge_bottom'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                  end: top ? Alignment.bottomCenter : Alignment.topCenter,
                  colors: [base.withValues(alpha: base.a * o), base.withValues(alpha: 0)],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _onMetrics(n.metrics, n.depth),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _onMetrics(n.metrics, n.depth),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            if (widget.top > 0) _fade(_before, widget.top, top: true),
            if (widget.bottom > 0) _fade(_after, widget.bottom, top: false),
          ],
        ),
      ),
    );
  }
}
