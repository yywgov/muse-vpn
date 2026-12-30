// 穿云 1.42.0 - 电脑版窗口内快捷键：Ctrl（Mac 上 Command）+ 1… 切到侧栏第几页（现在侧栏 3 页：首页、节点、设置），
// Ctrl / Command + K 打开设置搜索（设置项与分流规则页里的工具都能搜到）。只在窗口有焦点时生效，不注册系统全局热键，
// 手机上不加。与「全局快捷键」（desktop/hotkeys.dart，默认不绑定）互不影响。
// Part of 穿云 (GPLv3).

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 每次 +1 = 有人按了 Ctrl/Command K，设置页打开搜索。
final museSettingsSearchRequest = StateProvider<int>((ref) => 0);

const _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
];

/// 快捷键表：[tabCount] 页（最多 6），[mac] 时用 Command，否则 Ctrl。[onTab] 切页，[onSearch] 打开搜索。
Map<ShortcutActivator, VoidCallback> museDesktopPageKeys({required int tabCount, required bool mac, required ValueChanged<int> onTab, required VoidCallback onSearch}) => {
  for (var i = 0; i < tabCount && i < _digits.length; i++) SingleActivator(_digits[i], control: !mac, meta: mac): () => onTab(i),
  SingleActivator(LogicalKeyboardKey.keyK, control: !mac, meta: mac): onSearch,
};

/// 快捷键的文字说明（设置里与提示用）。
String museDesktopPageKeysHint({required int tabCount, required bool mac}) {
  final m = mac ? 'Command' : 'Ctrl';
  return '$m + 1–$tabCount 切换页面，$m + K 搜索设置';
}
