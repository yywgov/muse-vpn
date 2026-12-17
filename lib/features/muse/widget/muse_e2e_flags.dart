// 穿云 1.34.0 e2e 对照开关：只给手动「穿云 Android e2e」的对照构建用
// （`--dart-define=MUSE_E2E_LITE=true`，workflow 输入 lite）。打开后关掉 1.34.0 新加的玻璃层
// （出发板伪玻璃底与顶边高光带、连接条伪玻璃底、浮条 / 侧栏的 Inlet 选中块）和翻牌字（换成同字同色的普通文字、不翻），
// 用来区分「模拟器掉线 / 流量不符」是 1.34 的画面造成的还是环境造成的。
// 生产与 CI 构建都不传这个值：默认 false，行为与没有这个开关时完全相同。
// Part of 穿云 (GPLv3).

import 'package:flutter/foundation.dart';

abstract final class MuseE2eFlags {
  /// 编译期的值（`--dart-define=MUSE_E2E_LITE=true`）；默认 false。
  static const liteDefine = bool.fromEnvironment('MUSE_E2E_LITE');

  /// 测试用：覆盖 [liteDefine]（null = 用编译期的值）。
  @visibleForTesting
  static bool? debugLite;

  /// 关掉 1.34.0 的玻璃层与翻牌字。
  static bool get lite => debugLite ?? liteDefine;
}
