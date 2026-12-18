// 穿云 1.35.2 第 2 项：lib 里用户可见的字符串（Text、提示条、弹窗标题 / 正文、tooltip、输入框提示、系统通知、
// 错误说明）不出现英文句子；协议名、缩写、服务名等技术词在 museEnglishWhitelist 白名单里。注释不扫。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/error_text.dart';

/// 出现在这些位置的字面量算用户可见（1.35.2 #7：外面包了 museZh(…) 的同样算）
final _context = RegExp(
  r'''(?:\bText|SelectableText|TextSpan\(text:|showErrorToast|showInfoToast|showSuccessToast|showAlert\([^)]*?(?:title|text):|tooltip:|labelText:|hintText:|helperText:|errorText:|semanticsLabel:|semanticLabel:|\btitle:|\bsubtitle:|\blabel:|\bmessage:|\bhint:|MuseErrorText|MuseFriendlyError|MuseConfigIssue|CustomToast\.\w+|showCustomAlert\w*)\s*\(?\s*(?:museZh\(\s*)?(?:const\s+)?(?:'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)")''',
);

String _stripComments(String src) => src
    .split('\n')
    .map((l) {
      final t = l.trimLeft();
      if (t.startsWith('//')) return '';
      // 行尾注释（不在字符串里的 //）：粗略地只去掉「空格 + // 」之后的部分，且该行引号成对
      final i = l.indexOf(' // ');
      if (i >= 0 && "'".allMatches(l.substring(0, i)).length.isEven && '"'.allMatches(l.substring(0, i)).length.isEven) {
        return l.substring(0, i);
      }
      return l;
    })
    .join('\n');

void main() {
  test('判定：英文句子算，技术词 / 协议名 / 单个英文词不算', () {
    expect(museHasEnglishSentence('Camera Access Required'), isTrue);
    expect(museHasEnglishSentence('connection refused'), isTrue);
    expect(museHasEnglishSentence('VLESS · TLS'), isFalse);
    expect(museHasEnglishSentence('其他流媒体（Disney+ / HBO / Prime Video 等）'), isFalse);
    expect(museHasEnglishSentence('切换到 IPv6 后 DNS 走 HTTPS'), isFalse);
    expect(museHasEnglishSentence('已复制 \${n} 行'), isFalse);
    expect(museHasEnglishSentence('Hello'), isFalse);
  });

  test('lib 里用户可见的字符串没有英文句子', () {
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final p = f.path.replaceAll('\\', '/');
      if (!p.endsWith('.dart') || p.endsWith('.g.dart') || p.endsWith('.freezed.dart') || p.endsWith('.pb.dart') || p.endsWith('.pbenum.dart') || p.endsWith('.pbjson.dart') || p.endsWith('.pbgrpc.dart')) continue;
      if (p.startsWith('lib/gen/') || p.contains('/generated/')) continue;
      final src = _stripComments(f.readAsStringSync());
      for (final m in _context.allMatches(src)) {
        final v = m.group(1) ?? m.group(2) ?? '';
        if (museHasEnglishSentence(v)) {
          final line = src.substring(0, m.start).split('\n').length;
          bad.add('$p:$line  $v');
        }
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('全部经过映射层的入口都接上了', () {
    String read(String p) => File(p).readAsStringSync();
    expect(read('lib/core/notification/in_app_notification_controller.dart'), contains('museUserText(message)'));
    expect(read('lib/core/model/failures.dart'), contains('museChinesePair(p)'));
    expect(read('lib/core/router/dialog/widgets/custom_alert_dialog.dart'), contains('museChinesePair(err)'));
    expect(read('lib/features/muse/data/notify.dart'), contains('shownTitle = museUserText(title, error: false)'));
    expect(read('lib/features/muse/logs/logs_page.dart'), contains('museLogSummary(l.level, l.text)'));
  });
}
