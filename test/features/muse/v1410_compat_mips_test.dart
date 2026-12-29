// 穿云 1.41.0: 兼容内核 uses the mips TUN stack, 标准内核 keeps gVisor; the enum and the
// translation carry mips.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  test('mips is a real TUN stack and only 兼容内核 gets it', () {
    final en = _src('lib/singbox/model/singbox_config_enum.dart');
    expect(en, contains('mips;'));
    expect(en, contains('mips => t.pages.settings.inbound.tunImplementations.mips'));
    final repo = _src('lib/features/settings/data/config_option_repository.dart');
    expect(repo, contains('coreKind == MuseCoreKind.compat ? TunImplementation.mips : TunImplementation.gvisor'));
    final tr = _src('assets/translations/zh-CN.i18n.json');
    expect(tr, contains('"mips": "MIPS"'));
  });
}
