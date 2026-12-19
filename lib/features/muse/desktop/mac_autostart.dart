// 穿云 1.36.0 (macOS) - 开机自启：在 ~/Library/LaunchAgents 放一个登录项 plist（登录时启动穿云并带
// --autostart，「开机自启时静默」照常生效）。不需要开发者签名，也不依赖额外的原生库。
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'dart:io';

import 'package:path/path.dart' as p;

const museMacLaunchAgentLabel = 'com.chuanyun.app.autostart';

String _xml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

/// 登录项 plist 的内容。
String museMacLaunchAgentPlist(String exe, List<String> args) {
  final items = [exe, ...args].map((a) => '\t\t<string>${_xml(a)}</string>').join('\n');
  return '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>Label</key>
\t<string>$museMacLaunchAgentLabel</string>
\t<key>ProgramArguments</key>
\t<array>
$items
\t</array>
\t<key>RunAtLoad</key>
\t<true/>
\t<key>ProcessType</key>
\t<string>Interactive</string>
</dict>
</plist>
''';
}

/// [home] 下登录项的位置。
String museMacLaunchAgentPath(String home) => p.join(home, 'Library', 'LaunchAgents', '$museMacLaunchAgentLabel.plist');

abstract final class MacAutostart {
  static String get _path => museMacLaunchAgentPath(Platform.environment['HOME'] ?? '');

  /// 登录项存在，且指向当前这个穿云（换了位置的旧登录项算没开）。
  static bool isEnabled() {
    final f = File(_path);
    if (!f.existsSync()) return false;
    return f.readAsStringSync().contains('<string>${_xml(Platform.resolvedExecutable)}</string>');
  }

  static Future<void> enable(List<String> args) async {
    final f = File(_path);
    await f.parent.create(recursive: true);
    await f.writeAsString(museMacLaunchAgentPlist(Platform.resolvedExecutable, args));
  }

  static Future<void> disable() async {
    final f = File(_path);
    if (f.existsSync()) await f.delete();
  }
}
