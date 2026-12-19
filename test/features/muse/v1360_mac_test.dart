// 穿云 1.36.0 Mac 版：系统代理的备份 / 还原（networksetup）与崩溃守护进程、TUN 增强模式的管理员密码、
// 菜单栏图标与菜单、开机自启（登录项 plist）、内核库位置、macOS 工程与 CI（通用二进制 DMG、ad-hoc 签名、冒烟）。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/muse/data/mac_proxy_guard.dart';
import 'package:hiddify/features/muse/data/windows_admin.dart';
import 'package:hiddify/features/muse/desktop/mac_autostart.dart';
import 'package:hiddify/features/muse/logic/connect_flow.dart';
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/muse/settings/service_mode_switch.dart';
import 'package:hiddify/features/muse/settings/windows_settings.dart';
import 'package:hiddify/features/system_tray/notifier/system_tray_notifier.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface_desktop.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';

const _services = '''An asterisk (*) denotes that a network service is disabled.
Ethernet
Wi-Fi
*Thunderbolt Bridge
''';

void main() {
  group('networksetup 解析', () {
    test('网络服务：跳过说明行和已停用的', () {
      expect(museMacParseServices(_services), ['Ethernet', 'Wi-Fi']);
    });

    test('代理设置：Enabled / Server / Port', () {
      final p = museMacParseProxy('Enabled: Yes\nServer: 127.0.0.1\nPort: 12334\nAuthenticated Proxy Enabled: 0\n');
      expect(p.enabled, isTrue);
      expect(p.server, '127.0.0.1');
      expect(p.port, 12334);
      expect(p.pointsAt(12334), isTrue);
      expect(p.pointsAt(7890), isFalse);
      final off = museMacParseProxy('Enabled: No\nServer: \nPort: 0\n');
      expect(off.enabled, isFalse);
      expect(off.pointsAt(12334), isFalse);
    });

    test('scutil --proxy：开着且指向 127.0.0.1:端口 才算穿云的', () {
      const on = '<dictionary> {\n  HTTPEnable : 1\n  HTTPPort : 12334\n  HTTPProxy : 127.0.0.1\n}';
      expect(museMacScutilPointsAtUs(on, 12334), isTrue);
      expect(museMacScutilPointsAtUs(on, 7890), isFalse);
      expect(museMacScutilPointsAtUs(on.replaceFirst('HTTPEnable : 1', 'HTTPEnable : 0'), 12334), isFalse);
      expect(museMacScutilPointsAtUs('<dictionary> {\n  SOCKSEnable : 1\n  SOCKSPort : 12334\n  SOCKSProxy : localhost\n}', 12334), isTrue);
    });
  });

  group('备份与还原', () {
    final saved = {
      'Wi-Fi': {
        MuseMacProxyKind.web: const MuseMacProxy(enabled: false, server: 'original.example', port: 8080),
        MuseMacProxyKind.secureWeb: const MuseMacProxy(enabled: true, server: '10.0.0.2', port: 3128),
        MuseMacProxyKind.socks: const MuseMacProxy(enabled: false),
      },
    };

    test('备份可以原样读回', () {
      final back = museMacDecodeBackup(museMacEncodeBackup(saved));
      expect(back['Wi-Fi']![MuseMacProxyKind.web]!.server, 'original.example');
      expect(back['Wi-Fi']![MuseMacProxyKind.secureWeb]!.enabled, isTrue);
      expect(back['Wi-Fi']![MuseMacProxyKind.socks]!.enabled, isFalse);
      expect(museMacDecodeBackup('不是 json'), isEmpty);
    });

    test('还原命令：地址放回、开关按原样（关着的仍关着）', () {
      final cmds = museMacRestoreCommands(saved);
      expect(cmds, [
        ['-setwebproxy', 'Wi-Fi', 'original.example', '8080'],
        ['-setwebproxystate', 'Wi-Fi', 'off'],
        ['-setsecurewebproxy', 'Wi-Fi', '10.0.0.2', '3128'],
        ['-setsecurewebproxystate', 'Wi-Fi', 'on'],
        ['-setsocksfirewallproxystate', 'Wi-Fi', 'off'],
      ]);
    });

    test('还原脚本：只在系统代理仍指向穿云时动手，服务名带引号', () {
      final s = museMacRestoreScript({
        "Bob's Wi-Fi": {MuseMacProxyKind.web: const MuseMacProxy(enabled: false)},
      }, 12334);
      expect(s, startsWith('#!/bin/sh'));
      expect(s, contains('scutil --proxy'));
      expect(s, contains('Port : 12334\$" || exit 0'));
      expect(s, contains(r"'Bob'\''s Wi-Fi'"));
      expect(s, contains('/usr/sbin/networksetup'));
    });

    test('守护进程：等穿云的管道关闭（退出 / 崩溃 / 被结束），不轮询', () {
      final g = museMacGuardScript('/tmp/a b/mac-proxy-restore.sh');
      expect(g, startsWith('cat >/dev/null'));
      expect(g, contains("'/tmp/a b/mac-proxy-restore.sh'"));
      expect(g, isNot(contains('while')));
      final src = File('lib/features/muse/data/mac_proxy_guard.dart').readAsStringSync();
      expect(src, contains('ProcessStartMode.detachedWithStdio'));
      expect(src, isNot(contains('Timer.periodic')));
    });

    test('连接前备份、断开 / 失败后还原、启动时清理（与 Windows 同一时机）', () {
      final core = File('lib/hiddifycore/hiddify_core_service.dart').readAsStringSync();
      expect(core, contains('MacProxyGuard.saveBeforeConnect'));
      expect(core, contains('MacProxyGuard.restore("断开")'));
      expect(core, contains('MacProxyGuard.restore("连接失败")'));
      final boot = File('lib/bootstrap.dart').readAsStringSync();
      expect(boot, contains('MacProxyGuard.startUp'));
    });
  });

  group('TUN 增强模式', () {
    test('Mac 只有系统代理（推荐）和 TUN 增强模式', () {
      expect(museModeTitle(ServiceMode.systemProxy, mac: true), '系统代理（推荐）');
      expect(museModeTitle(ServiceMode.tun, mac: true), 'TUN 增强模式（需管理员密码）');
      final src = File('lib/singbox/model/singbox_config_enum.dart').readAsStringSync();
      expect(src, contains('if (Platform.isWindows || Platform.isMacOS) {\n      return [systemProxy, tun];'));
    });

    test('管理员密码提示是中文', () {
      final t = museTunAdminTexts(mac: true, waiting: false);
      expect(t.title, '需要管理员密码');
      expect(t.message, contains('管理员密码'));
      expect(t.button, '输入密码');
      expect(museTunAdminTexts(mac: true, waiting: true).message, contains('暂时使用系统代理'));
      expect(museMacAdminPrompt, contains('TUN 增强模式'));
    });

    test('osascript：以管理员身份、保留当前用户的 HOME、路径带引号', () {
      final s = museMacAdminAppleScript('/Applications/穿云.app/Contents/MacOS/Chuanyun', "/Users/o'k");
      expect(s, startsWith('do shell script "'));
      expect(s, endsWith('with administrator privileges'));
      expect(s, contains('with prompt "$museMacAdminPrompt"'));
      expect(s, contains("HOME='/Users/o'\\\\''k'"));
      expect(s, contains("'/Applications/穿云.app/Contents/MacOS/Chuanyun' --tun-elevated"));
    });

    test('没有 root 时 TUN 先用系统代理（不会断网）', () {
      final src = File('lib/features/settings/data/config_option_repository.dart').readAsStringSync();
      expect(src, contains('(PlatformUtils.isWindows || PlatformUtils.isMacOS) && chosenMode == ServiceMode.tun'));
    });
  });

  group('菜单栏', () {
    test('菜单：连接 / 断开、TUN 增强模式、开机自启、Bash / Zsh 代理命令、显示窗口、退出', () {
      final spec = museTrayMenuSpec(
        const Disconnected(),
        MuseRouteMode.values.first,
        serviceMode: ServiceMode.systemProxy,
        autoStart: true,
        copyEnv: true,
        mac: true,
      );
      expect(spec.firstWhere((e) => e.key == 'connection').label, '连接');
      expect(spec.firstWhere((e) => e.key == 'svc:tun').label, 'TUN 增强模式');
      expect(spec.firstWhere((e) => e.key == 'autostart').checked, isTrue);
      expect(spec.firstWhere((e) => e.key == 'env').children.map((e) => e.label), ['Bash / Zsh']);
      expect(spec.last.label, '退出');
    });

    test('未连接用模板图（随深浅色反色），图标与 1.25 同图生成', () {
      expect(museTrayMacIdlePng, 'assets/images/tray_icon_mac.png');
      expect(File(museTrayMacIdlePng).existsSync(), isTrue);
      expect(File('pubspec.yaml').readAsStringSync(), contains('- assets/images/tray_icon_mac.png'));
      final tray = File('lib/features/system_tray/notifier/system_tray_notifier.dart').readAsStringSync();
      expect(tray, contains('isTemplate: PlatformUtils.isMacOS && icon == museTrayMacIdlePng'));
      for (final px in [16, 32, 64, 128, 256, 512, 1024]) {
        expect(File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$px.png').existsSync(), isTrue);
      }
      final icns = File('macos/packaging/AppIcon.icns').readAsBytesSync();
      expect(String.fromCharCodes(icns.sublist(0, 4)), 'icns');
      expect(File('tool/gen_mac_icons.py').readAsStringSync(), contains('icon_transparent'));
    });
  });

  group('开机自启', () {
    test('登录项 plist：RunAtLoad、带 --autostart、路径转义', () {
      final s = museMacLaunchAgentPlist('/Applications/A&B.app/Contents/MacOS/Chuanyun', ['--autostart']);
      expect(s, contains('<string>$museMacLaunchAgentLabel</string>'));
      expect(s, contains('<string>/Applications/A&amp;B.app/Contents/MacOS/Chuanyun</string>'));
      expect(s, contains('<string>--autostart</string>'));
      expect(s, contains('<key>RunAtLoad</key>\n\t<true/>'));
      expect(museMacLaunchAgentPath('/Users/me'), '/Users/me/Library/LaunchAgents/com.chuanyun.app.autostart.plist');
    });
  });

  group('内核与错误提示', () {
    test('内核从 .app 的 Frameworks 加载', () {
      final have = {'/A/穿云.app/Contents/Frameworks/hiddify-core.dylib'};
      expect(museMacCoreLibraryPath('/A/穿云.app/Contents/MacOS/Chuanyun', exists: have.contains), have.first);
      expect(museMacCoreLibraryPath('/x/Chuanyun', exists: (_) => false), 'hiddify-core.dylib');
    });

    test('内核加载失败时给 Mac 的中文指引', () {
      final f = museFriendlyError("Failed to load dynamic library 'hiddify-core.dylib': dlopen(...) image not found")!;
      expect(f.title, '内核文件无法加载');
      expect(f.hint, contains('仍要打开'));
    });
  });

  group('macOS 工程与 CI', () {
    test('工程：名字、标识、中文菜单、不开沙盒、关库校验、菜单栏常驻', () {
      final info = File('macos/Runner/Info.plist').readAsStringSync();
      expect(info, contains('<string>穿云</string>'));
      final cfg = File('macos/Runner/Configs/AppInfo.xcconfig').readAsStringSync();
      expect(cfg, contains('PRODUCT_NAME = Chuanyun'));
      expect(cfg, contains('PRODUCT_BUNDLE_IDENTIFIER = com.chuanyun.app'));
      final menu = File('macos/Runner/Base.lproj/MainMenu.xib').readAsStringSync();
      expect(menu, contains('title="退出穿云"'));
      expect(RegExp(r'title="(Quit|About|Edit|Window|Help)').hasMatch(menu), isFalse);
      final ent = File('macos/Runner/Release.entitlements').readAsStringSync();
      expect(ent, contains('<key>com.apple.security.app-sandbox</key>\n\t<false/>'));
      expect(ent, contains('com.apple.security.cs.disable-library-validation'));
      final app = File('macos/Runner/AppDelegate.swift').readAsStringSync();
      expect(app, contains('applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {\n    // 窗口关掉后仍在菜单栏运行'));
      expect(app, contains('return false'));
      expect(File('macos/Runner/Info.plist').readAsStringSync(), isNot(contains('hiddify')));
    });

    test('CI：内核用现有 tag 源码编通用库、ad-hoc 签名、DMG、冒烟、tag 时上传', () {
      final wf = File('.github/workflows/muse-macos.yml').readAsStringSync();
      expect(wf, contains('repository: yywgov/muse-core'));
      expect(wf, contains(r'echo "tag=v$ver"'));
      expect(wf, contains('make macos'));
      expect(wf, contains('lipo -archs'));
      expect(wf, contains('codesign --force --deep --sign -'));
      expect(wf, contains('Chuanyun-macOS-universal.dmg'));
      expect(wf, contains('tool/smoke/mac_smoke.sh'));
      expect(wf, contains('Chuanyun-macOS-universal.dmg.sha256'));
      // 只读内核仓库：不推送、不打 tag
      expect(wf, isNot(contains('git push')));
      expect(wf, isNot(contains('git tag')));
      expect(File('dependencies.properties').readAsStringSync(), contains('muse.core.version=5.0.0-chuanyun.25'));
    });

    test('冒烟：无界面启动、内核加载、系统代理设置并还原（断开 / kill -9 / 崩溃）', () {
      final s = File('tool/smoke/mac_smoke.sh').readAsStringSync();
      for (final id in ['launch', 'core', 'connect', 'proxy-set', 'proxy-request', 'disconnect-restore', 'kill-restore', 'restart-restores', 'crash-restore', 'universal']) {
        expect(s, contains('rec $id '), reason: id);
      }
      expect(s, contains('--silent'));
      final smoke = File('lib/features/muse/desktop/smoke_control.dart').readAsStringSync();
      expect(smoke, contains('MacProxyGuard.pointsAtUsNow'));
    });

    test('首次打开说明（中文）随 DMG 发', () {
      final t = File('macos/packaging/首次打开说明.txt').readAsStringSync();
      expect(t, contains('隐私与安全性'));
      expect(t, contains('仍要打开'));
      expect(t, contains('xattr -dr com.apple.quarantine'));
    });
  });
}
