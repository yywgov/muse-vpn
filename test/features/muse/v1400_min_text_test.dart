// 穿云 1.40.0：全局去小字（用户 12-26「全局去小字」）——实际渲染字号 ≥ 14、去小字不造成溢出 / 截断。
// 检查与页面清单在 min_text_cases.dart；四个文件各跑四分之一（第 1 / 4 片）。源码 lint 在 v1400_min_text_lint_test。
// Part of 穿云 (GPLv3).

import 'min_text_cases.dart';

void main() => museMinTextTests(0, 4);
