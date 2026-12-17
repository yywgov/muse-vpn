// 穿云 1.34.0 e2e 环境：模拟器固定为 37.4.2（build 16982698）。
// 37.3.10 + Flutter 3.44 以上在测试中途整机卡死约 80 s 后 qemu 退出（e2e #58–#71）；固定版本只换环境，检查一条不改。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final yml = File('.github/workflows/muse-android-e2e.yml').readAsStringSync();
  final sh = File('tool/emulator/run_e2e.sh').readAsStringSync();

  test('模拟器版本固定为 37.4.2（emulator-build 16982698），写在模拟器运行那一步里', () {
    final step = yml.substring(yml.indexOf('uses: reactivecircus/android-emulator-runner@v2'));
    final runner = step.substring(0, step.indexOf('\n      - '));
    expect(runner, contains("emulator-build: '16982698'"));
    // 只固定一次，不在别处另装一个版本覆盖它
    expect(RegExp('emulator-build:').allMatches(yml).length, 1);
    // 其余运行参数不变：Android 15、google_apis、x86_64、默认 4096M、跑同一个脚本
    expect(runner, contains('api-level: 35'));
    expect(runner, contains('target: google_apis'));
    expect(runner, contains('arch: x86_64'));
    expect(runner, contains("ram-size: \${{ inputs.ram || '4096M' }}"));
    expect(runner, contains('script: bash tool/emulator/run_e2e.sh'));
  });

  test('e2e 检查都还在（固定版本不删检查）', () {
    for (final check in [
      'status_bar',
      'fatal',
      'stops',
      'device_lost',
      'flutter drive',
    ]) {
      expect(sh, contains(check), reason: check);
    }
  });
}
