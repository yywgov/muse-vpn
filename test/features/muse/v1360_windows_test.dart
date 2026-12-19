// 穿云 1.36.0 Windows 专项：托盘菜单（连接 / 断开 / 换节点 / 退出，中文）、关闭窗口到托盘可选、开机自启、
// 单实例、系统代理与 TUN 切换及管理员提示（中文）、退出 / 崩溃恢复系统代理（守护进程与 recovery 冒烟）、
// 窗口大小位置记忆、高 DPI 与快捷键、防火墙 / 安全软件拦截的中文指引、安装包升级保留数据。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/actions_at_closing.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/muse/logic/connect_flow.dart';
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/muse/settings/service_mode_switch.dart';
import 'package:hiddify/features/muse/settings/windows_settings.dart';
import 'package:hiddify/features/system_tray/notifier/system_tray_notifier.dart';
import 'package:hiddify/features/window/notifier/window_notifier.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';

final _cjk = RegExp(r'[\u4e00-\u9fff]');

List<String> _labels(List<MuseTrayItem> spec) => [
  for (final e in spec)
    if (e.key != '-') ...[e.label, ..._labels(e.children)],
];

void main() {
  group('托盘菜单', () {
    const nodes = [MuseTrayNode('hk', '香港 01', selected: true), MuseTrayNode('jp', '日本 02')];

    test('未连接：连接、接管方式、开机自启、显示窗口、退出，全是中文', () {
      final spec = museTrayMenuSpec(
        const Disconnected(),
        MuseRouteMode.values.first,
        serviceMode: ServiceMode.systemProxy,
        autoStart: false,
        copyEnv: true,
      );
      final keys = spec.map((e) => e.key).toList();
      expect(spec.firstWhere((e) => e.key == 'connection').label, '连接');
      expect(keys, containsAll(['svc:proxy', 'svc:tun', 'autostart', 'dashboard', 'quit']));
      expect(spec.last.key, 'quit');
      expect(spec.last.label, '退出');
      for (final l in _labels(spec)) {
        expect(_cjk.hasMatch(l) || l.contains('PowerShell') || l.contains('CMD') || l.contains('Bash') || l.contains('TUN'), isTrue, reason: l);
      }
    });

    test('已连接：断开 + 节点子菜单可直接换节点', () {
      final spec = museTrayMenuSpec(const Connected(), MuseRouteMode.values.first, nodes: nodes, serviceMode: ServiceMode.systemProxy);
      expect(spec.firstWhere((e) => e.key == 'connection').label, '断开');
      final sub = spec.firstWhere((e) => e.key == 'nodes');
      expect(sub.label, '节点');
      final picks = sub.children.where((e) => e.key.startsWith('node:')).toList();
      expect(picks.map((e) => e.key), ['node:hk', 'node:jp']);
      expect(picks.first.checked, isTrue);
      expect(sub.children.map((e) => e.label), contains('测延迟'));
    });

    test('切换中的连接项不可点（不会重复连接）', () {
      for (final s in const [Connecting(), Disconnecting()]) {
        final c = museTrayMenuSpec(s, MuseRouteMode.values.first).firstWhere((e) => e.key == 'connection');
        expect(c.disabled, isTrue);
        expect(c.label, endsWith('…'));
      }
    });

    test('接管方式在托盘里勾选当前项', () {
      final spec = museTrayMenuSpec(const Disconnected(), MuseRouteMode.values.first, serviceMode: ServiceMode.tun);
      expect(spec.firstWhere((e) => e.key == 'svc:tun').checked, isTrue);
      expect(spec.firstWhere((e) => e.key == 'svc:proxy').checked, isFalse);
      expect(spec.firstWhere((e) => e.key == 'svc:tun').label, 'TUN 模式');
    });

    test('托盘图标：每种状态都有 Windows 用的 .ico', () {
      for (final f in ['tray_icon', 'tray_icon_dark', 'tray_icon_connected', 'tray_icon_connecting', 'tray_icon_disconnected', 'tray_icon_warning']) {
        expect(File('assets/images/$f.ico').existsSync(), isTrue, reason: f);
      }
    });
  });

  group('关闭窗口与窗口记忆', () {
    test('关闭窗口默认留在托盘，可改成退出或每次询问', () {
      final src = File('lib/core/preferences/general_preferences.dart').readAsStringSync();
      expect(src, contains('ActionsAtClosing.hide, // 穿云'));
      expect(ActionsAtClosing.values.map((e) => e.name), containsAll(['ask', 'hide', 'exit']));
      final settings = File('lib/features/muse/settings/windows_settings.dart').readAsStringSync();
      expect(settings, contains("title: '关闭窗口时'"));
    });

    test('窗口大小、位置、最大化都记住，离开屏幕的位置不恢复（居中）', () {
      final src = File('lib/features/window/notifier/window_notifier.dart').readAsStringSync();
      expect(src, contains('Preferences.windowSize'));
      expect(src, contains('Preferences.windowPosition'));
      expect(src, contains('Preferences.windowMaximized'));
      expect(src, contains('checkWindowVisivility'));
      expect(src, contains('center: !isWindowVisible'));
      final wrapper = File('lib/features/window/widget/window_wrapper.dart').readAsStringSync();
      expect(wrapper, contains('saveWindowState'));
      expect(minimumWindowSize.width, greaterThanOrEqualTo(360));
    });
  });

  group('单实例、高 DPI、快捷键、开机自启', () {
    test('单实例：命名互斥体，第二次打开把已有窗口找回来', () {
      final src = File('windows/runner/main.cpp').readAsStringSync();
      expect(src, contains('CreateMutex'));
      expect(src, contains('ChuanyunMutex'));
      expect(src, contains('ERROR_ALREADY_EXISTS'));
    });

    test('高 DPI：清单里 PerMonitorV2', () {
      final m = File('windows/runner/runner.exe.manifest').readAsStringSync();
      expect(m, contains('PerMonitorV2'));
    });

    test('键盘快捷键：应用内快捷键与全局快捷键都在', () {
      expect(File('lib/features/shortcut/shortcut_wrapper.dart').existsSync(), isTrue);
      final hk = File('lib/features/muse/desktop/hotkeys.dart').readAsStringSync();
      expect(hk, contains('hotKeyManager'));
    });

    test('开机自启带 --autostart（「开机自启时静默」据此区分），Windows 用注册表 Run 项', () {
      final src = File('lib/features/auto_start/notifier/auto_start_notifier.dart').readAsStringSync();
      expect(src, contains("const museAutostartArgs = ['--autostart'];"));
      expect(src, contains('launchAtStartup.setup('));
    });
  });

  group('系统代理 / TUN 切换与管理员提示', () {
    test('Windows 只有系统代理和 TUN 两种，TUN 未提权时先问', () {
      expect(museModeStep(ServiceMode.systemProxy, ServiceMode.tun, elevated: false), MuseModeStep.needsAdmin);
      expect(museModeStep(ServiceMode.systemProxy, ServiceMode.tun, elevated: true), MuseModeStep.apply);
      expect(museModeStep(ServiceMode.tun, ServiceMode.systemProxy, elevated: false), MuseModeStep.apply);
      expect(museModeStep(ServiceMode.tun, ServiceMode.tun, elevated: false), MuseModeStep.none);
    });

    test('提示文字是中文，Windows 说「管理员身份」', () {
      final t = museTunAdminTexts(mac: false, waiting: false);
      expect(t.title, '需要管理员权限');
      expect(t.message, museTunAdminMessage);
      expect(t.button, '重新打开');
      expect(museTunAdminTexts(mac: false, waiting: true).message, contains('暂时使用系统代理'));
      expect(museModeTitle(ServiceMode.tun, mac: false), 'TUN 模式（需管理员）');
      expect(museModeTitle(ServiceMode.systemProxy, mac: false), '系统代理');
    });
  });

  group('防火墙 / 安全软件拦截的中文指引', () {
    test('本地端口被拦（WSAEACCES 10013）不再误报成「端口被占用」', () {
      const raw =
          'listen tcp 127.0.0.1:12334: bind: An attempt was made to access a socket in a way forbidden by its access permissions.';
      final f = museFriendlyError(raw)!;
      expect(f.title, '被防火墙或安全软件拦截');
      expect(f.hint, contains('允许应用通过防火墙'));
      expect(f.hint, contains('专用'));
      // 真正的端口占用照旧
      expect(museFriendlyError('listen tcp 127.0.0.1:12334: bind: address already in use')!.title, '本地端口被占用');
    });

    test('内核文件被隔离 / 缺失', () {
      expect(
        museFriendlyError('Operation did not complete successfully because the file contains a virus or potentially unwanted software.')!.title,
        '内核文件被安全软件隔离',
      );
      expect(
        museFriendlyError("Invalid argument(s): Failed to load dynamic library 'hiddify-core.dll': error code: 126")!.title,
        '内核文件缺失',
      );
      expect(museFriendlyError('something new'), isNull);
    });

    test('提示框：中文标题 + 指引，原文放在「详细信息」', () {
      final p = museFriendlyPresent((type: '连接失败', message: 'bind: ... forbidden by its access permissions'));
      expect(p.type, '被防火墙或安全软件拦截');
      expect(p.message, contains('详细信息：'));
    });
  });

  group('退出 / 崩溃恢复系统代理', () {
    test('守护进程随包发布，recovery 冒烟仍在 CI 门槛里', () {
      expect(File('windows/guard/guard.cpp').existsSync(), isTrue);
      final wf = File('.github/workflows/muse-windows.yml').readAsStringSync();
      expect(wf, contains('ChuanyunGuard.exe not bundled'));
      expect(wf, contains('recovery_smoke.ps1'));
      expect(wf, contains('"recovery:\${{ steps.smoke_recovery.outcome }}"'));
    });
  });

  group('安装包升级保留数据', () {
    test('安装 / 升级不删用户数据目录（只删程序目录里的旧文件）', () {
      final iss = File('windows/packaging/inno/chuanyun.iss').readAsStringSync();
      final install = RegExp(r'\[InstallDelete\]([\s\S]*?)\n\[').firstMatch(iss)!.group(1)!;
      expect(install.toLowerCase(), isNot(contains('appdata')));
      expect(install, isNot(contains('{userappdata}')));
      for (final line in install.split('\n').where((l) => l.startsWith('Type:'))) {
        expect(line, contains('{app}'), reason: line);
      }
    });

    test('安装冒烟：升级前写标记，升级后核对设置文件和标记都在', () {
      final s = File('tool/smoke/installer_smoke.ps1').readAsStringSync();
      expect(s, contains('"data-before"'));
      expect(s, contains('"data-kept"'));
      expect(s, contains(r'Chuanyun\Chuanyun'));
      expect(s.indexOf('"data-before"'), lessThan(s.indexOf('"upgrade"')));
      expect(s.indexOf('"data-kept"'), greaterThan(s.indexOf('"upgrade"')));
      // PowerShell 5.1 按 ANSI 读无 BOM 脚本：只能有 ASCII
      expect(File('tool/smoke/installer_smoke.ps1').readAsBytesSync().every((b) => b < 128), isTrue);
    });
  });
}
