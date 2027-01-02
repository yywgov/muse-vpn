// 穿云 1.45.0 - 出口 IP 变化提示：只在「连接、切换节点、切换场景」这三件事之后比对一次出口 IP，
// 和上次记下的不一样就提示一次。没有后台检测、没有轮询、不计时：这里只有判断和文案
// （测试 v1450_exit_change_test）；接线在 home/exit_card.dart（出口检测拿到结果时调用）。
// Part of 穿云 (GPLv3).

/// 触发比对的三件事。
enum MuseExitChangeTrigger {
  connect('连接后'),
  node('切换节点后'),
  scene('切换场景后');

  const MuseExitChangeTrigger(this.label);

  final String label;
}

/// 事件后多久内拿到的出口结果还算「这次事件的」；过了就不比对（不提示），避免隔很久的自动刷新也弹提示。
const museExitChangeWindow = Duration(minutes: 2);

/// 比对闸门：事件发生时 [arm]，出口检测拿到 IP 时 [take]。一次事件最多提示一次。
class MuseExitChangeGate {
  MuseExitChangeTrigger? _trigger;
  DateTime? _at;

  MuseExitChangeTrigger? get armed => _trigger;

  /// 事件发生（连接 / 切换节点 / 切换场景）。后一件事覆盖前一件；只有一点例外：切换场景 / 节点
  /// 引起的重连（窗口内紧跟着的「连接」）仍算原来那件事，提示里写「切换场景后」。
  void arm(MuseExitChangeTrigger t, DateTime now) {
    final cur = _trigger;
    final at = _at;
    final keep = t == MuseExitChangeTrigger.connect && cur != null && cur != MuseExitChangeTrigger.connect && at != null && now.difference(at) <= museExitChangeWindow;
    _trigger = keep ? cur : t;
    _at = now;
  }

  /// 断开：作废。
  void disarm() {
    _trigger = null;
    _at = null;
  }

  /// 出口检测拿到了 [ip]。返回 (要提示的话 or null, 要记下的新 IP or null)。
  /// 没有待比对的事件（或已超出 [museExitChangeWindow]）：不提示也不改记录。
  /// 第一次（[last] 为空）：只记下，不提示。
  ({String? message, String? remember}) take({
    required String ip,
    required String last,
    required DateTime now,
    String country = '',
    bool enabled = true,
  }) {
    final t = _trigger;
    final at = _at;
    if (t == null || at == null) return (message: null, remember: null);
    disarm();
    if (now.difference(at) > museExitChangeWindow || ip.trim().isEmpty) return (message: null, remember: null);
    final cur = ip.trim();
    final prev = last.trim();
    if (prev.isEmpty || prev == cur) return (message: null, remember: prev == cur ? null : cur);
    return (message: enabled ? museExitChangeText(t, from: prev, to: cur, country: country) : null, remember: cur);
  }
}

/// 「切换节点后出口 IP 变了：1.2.3.4 → 5.6.7.8（日本）」
String museExitChangeText(MuseExitChangeTrigger t, {required String from, required String to, String country = ''}) {
  final where = country.trim().isEmpty ? '' : '（${country.trim()}）';
  return '${t.label}出口 IP 变了：$from → $to$where';
}
