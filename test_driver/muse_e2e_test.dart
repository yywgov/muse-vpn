// 穿云 1.2.1 - host side of the emulator end-to-end run (see test_driver/muse_e2e.dart).
// Takes real device screenshots (adb screencap, status bar included) of every main page in the
// light and true-black themes, connects the real VPN with SOCKS test nodes served by the CI host,
// drives traffic from another app uid (adb shell) through the tunnel (served by the SOCKS nodes
// themselves, see tool/emulator/socks_nodes.py), compares the speeds and totals the app shows
// with the nodes' byte counters per phase (connected, reconnect, node switch, background/resume),
// and times a full manual node test.
// Writes out/e2e/results.json and out/e2e/*.png. Exit code != 0 when connecting fails or the
// speeds stay 0 while traffic flows.
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';

const pkg = 'com.chuanyun.app';
final out = Directory('out/e2e');
final results = <String, Object?>{};
final failures = <String>[];

Future<ProcessResult> adb(List<String> args) => Process.run('adb', args);

Future<void> sleep(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

late FlutterDriver driver;

Future<String> cmd(String c) async {
  final r = await driver.requestData(c, timeout: const Duration(seconds: 120));
  if (r.startsWith('error:')) stdout.writeln('[e2e] $c -> $r');
  return r;
}

/// System "isn't responding" dialogs of other apps (the emulator's launcher) would cover the
/// screenshot: dismiss them first.
Future<void> dismissSystemDialogs() async {
  for (var i = 0; i < 3; i++) {
    final w = await adb(['shell', 'dumpsys window | grep -E "mCurrentFocus|Application Not Responding|isn.t responding"']);
    final text = '${w.stdout}';
    if (!text.contains('Not Responding') && !text.contains('responding')) return;
    stdout.writeln('[e2e] dismissing system dialog: ${text.trim()}');
    await adb(['shell', 'input', 'keyevent', 'KEYCODE_BACK']);
    await sleep(800);
  }
}

Future<void> shot(String name, {int settleMs = 1600}) async {
  await sleep(settleMs);
  await dismissSystemDialogs();
  final r = await Process.run('adb', ['exec-out', 'screencap', '-p'], stdoutEncoding: null);
  File('${out.path}/$name.png').writeAsBytesSync(r.stdout as List<int>);
  stdout.writeln('[e2e] shot $name');
}

Future<void> nightMode(bool on) async {
  await adb(['shell', 'cmd', 'uimode', 'night', on ? 'yes' : 'no']);
  await sleep(1200);
}

/// The test subscription: SOCKS5 nodes on the CI host (10.0.2.2 from the emulator) with added
/// latency per port, plus two unreachable nodes that time out (protocol names must show).
const profile = '''
{"outbounds":[
 {"type":"socks","tag":"🇭🇰 香港 01","server":"10.0.2.2","server_port":11080,"version":"5"},
 {"type":"socks","tag":"🇯🇵 日本 02","server":"10.0.2.2","server_port":11081,"version":"5"},
 {"type":"socks","tag":"🇸🇬 新加坡 03","server":"10.0.2.2","server_port":11082,"version":"5"},
 {"type":"socks","tag":"🇺🇸 美国 04","server":"10.0.2.2","server_port":11083,"version":"5"},
 {"type":"socks","tag":"🇹🇼 台湾 05","server":"10.0.2.2","server_port":11084,"version":"5"},
 {"type":"socks","tag":"🇰🇷 韩国 06","server":"10.0.2.2","server_port":11085,"version":"5"},
 {"type":"socks","tag":"🇬🇧 英国 07","server":"10.0.2.2","server_port":11086,"version":"5"},
 {"type":"socks","tag":"🇩🇪 德国 08","server":"10.0.2.2","server_port":11087,"version":"5"},
 {"type":"vless","tag":"🇫🇷 法国 09","server":"10.0.2.2","server_port":9,"uuid":"6e5a4c1e-1a2b-4c3d-8e9f-0a1b2c3d4e5f"},
 {"type":"hysteria2","tag":"🇨🇦 加拿大 10","server":"10.0.2.2","server_port":9,"password":"x","tls":{"enabled":true,"server_name":"example.com","insecure":true}}
]}
''';

Future<Map<String, dynamic>> status() async => jsonDecode(await cmd('status')) as Map<String, dynamic>;

Future<bool> waitRunning(bool want, {int seconds = 60}) async {
  for (var i = 0; i < seconds * 2; i++) {
    final s = await status();
    if (s['running'] == want) return true;
    await sleep(500);
  }
  return false;
}

/// Byte counters of the SOCKS test nodes (tool/emulator/socks_nodes.py control port).
Future<Map<String, dynamic>> nodeCounters({bool stop = false}) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  try {
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:11990/${stop ? 'stop' : 'counters'}'));
    final res = await req.close();
    return jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

Map<String, int> portBytes(Map<String, dynamic> c) =>
    (c['ports'] as Map<String, dynamic>).map((k, v) => MapEntry(k, v as int));

const stopFile = '/data/local/tmp/e2e_stop';

/// Test traffic that needs no outside host: a CONNECT to 203.0.113.7 (TEST-NET-3, not CN, so the
/// rules send it through the node) is answered by the SOCKS node itself at ~1 MiB/s.
const sinkIp = '203.0.113.7';

String loopFor(String host, {String path = '/stream'}) =>
    'rm -f $stopFile; while [ ! -f $stopFile ]; do printf "GET $path HTTP/1.1\\r\\nHost: $host\\r\\nUser-Agent: curl/8\\r\\nConnection: close\\r\\n\\r\\n" | toybox nc -w 10 $host 80 > /dev/null 2>&1; sleep 1; done';

Future<void> stopTraffic(Process proc) async {
  await adb(['shell', 'touch $stopFile; pkill -f "toybox nc" ; pkill nc ; true']);
  if (await nodeCountersSafe(stop: true) == null) stdout.writeln('[e2e] control port not reachable');
  proc.kill();
  await sleep(2500); // let the last samples drain
}

Future<Map<String, dynamic>?> nodeCountersSafe({bool stop = false}) async {
  try {
    return await nodeCounters(stop: stop);
  } catch (e) {
    stdout.writeln('[e2e] node counters: $e');
    return null;
  }
}

/// One traffic phase: runs [shellLoop] in the emulator shell (uid 2000, so it goes through the
/// VPN), samples the speeds the app shows once a second for [seconds], then stops the loop and
/// compares what the app counted with what the SOCKS nodes carried in the same window.
/// [proxied] phases must show speed on (almost) every sample once the traffic is flowing.
Future<Map<String, Object?>> trafficPhase(String name, String shellLoop, int seconds,
    {bool proxied = true, String? shotName, String? expectPort, Future<void> Function()? afterStart}) async {
  final before = jsonDecode(await cmd('stats')) as Map<String, dynamic>;
  final nodesBefore = await nodeCountersSafe();
  final proc = await Process.start('adb', ['shell', shellLoop]);
  if (afterStart != null) await afterStart();
  var maxUp = 0, maxDown = 0, zeroDown = 0;
  final samples = <String>[];
  for (var i = 0; i < seconds; i++) {
    await sleep(1000);
    final s = jsonDecode(await cmd('stats')) as Map<String, dynamic>;
    final up = s['up'] as int, down = s['down'] as int;
    samples.add('$up/$down');
    if (up > maxUp) maxUp = up;
    if (down > maxDown) maxDown = down;
    if (i >= 3 && down <= 0) zeroDown++; // the first seconds are connection set-up
    if (shotName != null && i == seconds ~/ 2) await shot(shotName, settleMs: 0);
  }
  await stopTraffic(proc);
  final after = jsonDecode(await cmd('stats')) as Map<String, dynamic>;
  final nodesAfter = await nodeCountersSafe();
  final perPort = <String, int>{};
  var nodeDelta = 0;
  if (nodesBefore != null && nodesAfter != null) {
    final b = portBytes(nodesBefore), a = portBytes(nodesAfter);
    for (final k in a.keys) {
      final d = a[k]! - (b[k] ?? 0);
      if (d > 0) perPort[k] = d;
      nodeDelta += d;
    }
  }
  final appDown = (after['downTotal'] as int) - (before['downTotal'] as int);
  final r = <String, Object?>{
    'maxUp': maxUp,
    'maxDown': maxDown,
    'zeroDownSamples': zeroDown,
    'appDownDelta': appDown,
    'appUpDelta': (after['upTotal'] as int) - (before['upTotal'] as int),
    'nodeDelta': nodeDelta,
    'nodePerPort': perPort,
    'current': after['current'],
  };
  results['traffic_$name'] = {...r, 'samples': samples};
  stdout.writeln('[e2e] traffic $name: $r');
  if (proxied) {
    if (nodeDelta < 2 * 1024 * 1024) {
      failures.add('$name: test traffic did not flow through the nodes (node bytes $nodeDelta) - test setup, not the app');
    } else {
      if (maxDown <= 0) failures.add('$name: app showed ↓0B/s the whole time while the node carried $nodeDelta B');
      if (zeroDown > 1) failures.add('$name: app showed ↓0B/s on $zeroDown samples while traffic flowed');
      // the app's own total must roughly match what the node carried (other traffic is small)
      if (appDown < nodeDelta * 0.5 || appDown > nodeDelta * 2 + 4 * 1024 * 1024) {
        failures.add('$name: app counted $appDown B down, node carried $nodeDelta B');
      }
      if (expectPort != null && (perPort[expectPort] ?? 0) < nodeDelta * 0.8) {
        failures.add('$name: traffic was expected on node port $expectPort, got $perPort');
      }
    }
  }
  return r;
}

Future<void> scrollSafe(String key, double dy) async {
  try {
    await driver.waitFor(find.byValueKey(key), timeout: const Duration(seconds: 10));
    await driver.scroll(find.byValueKey(key), 0, dy, const Duration(milliseconds: 400), timeout: const Duration(seconds: 20));
  } catch (e) {
    print('scroll $key skipped: $e');
  }
}

Future<void> pages(String theme) async {
  await cmd('go:home');
  await shot('$theme-01-home-connected', settleMs: 2500);
  // 1.12.0: the 首页 list is `home_dashboard` (1.11.0 removed `home_node_list`, and the driver waited
  // for it until the job timed out). A scroll that cannot find its target is skipped, never waited on.
  await scrollSafe('home_dashboard', -260);
  await shot('$theme-02-home-mid-scroll');
  await scrollSafe('home_dashboard', 260);
  for (final (i, page) in ['config', 'settings', 'perAppProxy', 'appList', 'nodes', 'tlsTricks', 'connections', 'logs', 'about', 'openSource'].indexed) {
    await cmd('go:$page');
    // the installed-app list loads from the system first
    await shot('$theme-${(i + 3).toString().padLeft(2, '0')}-$page', settleMs: page == 'appList' ? 6000 : 1600);
    // 1.20.2: config is no tab any more — the old route opens the 订阅 sheet on 节点, once; the next
    // page closes it (it sits on the root navigator, above the tabs)
    if (page == 'config') {
      final open = await cmd('subs');
      if (open != 'open:1') failures.add('$theme: go:config did not open the 订阅 sheet exactly once ($open)');
    } else if (page == 'settings') {
      final open = await cmd('subs');
      if (open != 'open:0') failures.add('$theme: the 订阅 sheet stayed open on 设置 ($open)');
    }
  }
  // 1.20.2: the 节点 title (订阅名 ▾) found by its key, not by a position on screen
  await cmd('go:nodes');
  try {
    await driver.tap(find.byValueKey('nodes_sub_switcher'), timeout: const Duration(seconds: 10));
    await shot('$theme-13b-subs-sheet');
    final open = await cmd('subs');
    if (open != 'open:1') failures.add('$theme: tapping 订阅名 ▾ did not open the 订阅 sheet ($open)');
  } catch (e) {
    failures.add('$theme: 订阅名 ▾ not found on 节点: $e');
  }
  await cmd('back');
  await sleep(600);
  await cmd('go:home');
  await sleep(800);
  await cmd('sheet');
  await shot('$theme-13-bottom-sheet');
  await cmd('back');
  await sleep(600);
  await cmd('go:settings');
  await sleep(800);
  await cmd('dialog');
  await shot('$theme-14-dialog');
  await cmd('back');
  await cmd('go:home');
}

/// 1.39.0：切到主题风格「飞行仪表台」，首页（仪表台首页、刻度盘、连接钮、当前节点）与节点页（四格统计）都渲染出来，
/// 各拍一张；最后切回经典。任何一处没出来都记进 failures。
Future<Map<String, Object?>> flightTheme() async {
  final r = <String, Object?>{};
  try {
    r['switch'] = await cmd('ui:flight');
    if (r['switch'] != 'ok:flight') failures.add('flight theme: switching did not stick (${r['switch']})');
    await cmd('go:home');
    for (final k in ['flight_home', 'flight_dial', 'flight_connect_switch', 'flight_current_node']) {
      try {
        await driver.waitFor(find.byValueKey(k), timeout: const Duration(seconds: 15));
        r[k] = true;
      } catch (e) {
        r[k] = false;
        failures.add('flight theme: $k not rendered on 首页: $e');
      }
    }
    await shot('flight-01-home', settleMs: 2500);
    await cmd('go:nodes');
    try {
      await driver.waitFor(find.byValueKey('flight_node_stats'), timeout: const Duration(seconds: 15));
      r['flight_node_stats'] = true;
    } catch (e) {
      r['flight_node_stats'] = false;
      failures.add('flight theme: flight_node_stats not rendered on 节点: $e');
    }
    await shot('flight-02-nodes');
  } catch (e) {
    failures.add('flight theme: $e');
  } finally {
    r['back'] = await cmd('ui:classic');
    await cmd('go:home');
    await sleep(1200);
  }
  return r;
}

Future<void> tapHomeConnect() async {
  await cmd('go:home');
  await sleep(1500);
  await driver.tap(find.byValueKey('home_connect_switch'), timeout: const Duration(seconds: 20));
}

Future<Map<String, Object?>> staleBgCoreThenTapHomeConnect() async {
  final r = <String, Object?>{};
  try {
    final nodes = jsonDecode(await cmd('nodes')) as Map<String, dynamic>;
    final vless = [for (final n in (nodes['items'] as List? ?? const [])) '${(n as Map)['tag']}'].firstWhere((t) => t.contains('法国 09'), orElse: () => '');
    if (vless.isNotEmpty) r['selectVless'] = await cmd('select:$vless');
    await cmd('disconnect');
    r['disconnected'] = await waitRunning(false, seconds: 30);
    await sleep(3000);
    r['bgPortBefore'] = await cmd('staleBgCore');
    await tapHomeConnect();
    final ok = await waitRunning(true, seconds: 60);
    final st = await status();
    r['connected'] = ok;
    r['status'] = st;
    await shot('light-stale-bg-core-home-connected', settleMs: 2500);
    if (!ok) failures.add('stale-bg-core: home connect failed: $st');
    if ('${st['error']}'.contains('createService')) failures.add('stale-bg-core: createService error: ${st['error']}');
    final n2 = jsonDecode(await cmd('nodes')) as Map<String, dynamic>;
    r['selectedAfter'] = n2['selected'];
  } catch (e) {
    r['error'] = '$e';
    failures.add('stale-bg-core: $e');
  }
  return r;
}

/// 1.13.0 (A2): the ways a phone starts 穿云 without the in-app button — home-screen widget tap
/// (QuickActionActivity TOGGLE, the widget's own PendingIntent), quick-settings tile, 开机自启 — then
/// 连 → 断 → 再连 with the 首页 button. Each must reach the wanted state; no crash (checked from logcat
/// by run_e2e.sh) and no createService error.
Future<Map<String, Object?>> launchPaths() async {
  final r = <String, Object?>{};
  Future<bool> want(String path, bool running, {int seconds = 45}) async {
    final ok = await waitRunning(running, seconds: seconds);
    final st = await status();
    r['$path-${running ? 'on' : 'off'}'] = {'ok': ok, 'status': st};
    if (!ok) failures.add('$path: did not switch to running=$running: $st');
    if ('${st['error']}'.contains('createService')) failures.add('$path: createService error: ${st['error']}');
    await sleep(2500);
    return ok;
  }

  try {
    if ((await status())['running'] != true) {
      await cmd('connect');
      await waitRunning(true, seconds: 60);
    }
    // 小组件: redraw with the current node (onUpdate / onNode), then the widget's tap twice
    r['widgetUpdate'] = await cmd('e2eWidget');
    for (final on in [false, true]) {
      await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.QuickActionActivity', '-a', 'com.chuanyun.app.action.TOGGLE']);
      await want('widget', on);
    }
    await shot('light-launch-widget-connected', settleMs: 1500);
    // 快捷开关磁贴
    // the tile only exists once it is in the panel and the panel has been opened (bound)
    r['addTile'] = '${(await adb(['shell', 'cmd', 'statusbar', 'add-tile', '$pkg/com.hiddify.hiddify.bg.TileService'])).stdout}'.trim();
    // 1.34.0（e2e #74）：add-tile 是异步的，系统界面忙时几秒后才写进面板；没进面板就点，点的是空气（两次都不切换）。
    // 先等磁贴真的出现在 sysui_qs_tiles 里（最多 30 s，没出现就再 add-tile 一次），再展开面板去点——点击与断言不变。
    const tileSpec = 'custom($pkg/com.hiddify.hiddify.bg.TileService)';
    var qs = '';
    for (var i = 0; i < 15; i++) {
      qs = '${(await adb(['shell', 'settings', 'get', 'secure', 'sysui_qs_tiles'])).stdout}'.trim();
      if (qs.contains(tileSpec)) break;
      if (i == 7) await adb(['shell', 'cmd', 'statusbar', 'add-tile', '$pkg/com.hiddify.hiddify.bg.TileService']);
      await sleep(2000);
    }
    r['qsTiles'] = qs;
    r['tileInPanel'] = qs.contains(tileSpec);
    for (final on in [false, true]) {
      await adb(['shell', 'cmd', 'statusbar', 'expand-settings']);
      await sleep(2000);
      final c = await adb(['shell', 'cmd', 'statusbar', 'click-tile', '$pkg/com.hiddify.hiddify.bg.TileService']);
      r['clickTile-$on'] = '${c.stdout}${c.stderr}'.trim();
      // e2e #16: the tile did start the service, but 穿云's screen stays paused under the panel and
      // only reads the new state when it comes back — close the panel and return to it, as a user does
      await sleep(3000);
      r['tileCore-$on'] = await cmd('bgPort');
      await adb(['shell', 'cmd', 'statusbar', 'collapse']);
      await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.MainActivity']);
      await want('tile', on);
    }
    await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.MainActivity']);
    await sleep(1500);
    // 开机自启: stopped (automation STOP), the user still wants the tunnel, then the boot path
    await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.QuickActionActivity', '-a', 'com.chuanyun.app.action.STOP']);
    await want('boot-before', false);
    await cmd('wantConnected');
    r['boot'] = await cmd('e2eBoot');
    if (r['boot'] != 'true') failures.add('boot: e2e_boot hook refused: ${r['boot']}');
    // at boot no screen is open: the service brings the core up by itself (17079 opens) …
    var bootCore = false;
    for (var i = 0; i < 60 && !bootCore; i++) {
      await sleep(1000);
      bootCore = await cmd('bgPort') == 'open';
    }
    r['boot-core'] = bootCore;
    if (!bootCore) failures.add('boot: the service did not start the core');
    // … and the user opens 穿云 later, which must show it connected
    await adb(['shell', 'input', 'keyevent', 'KEYCODE_HOME']);
    await sleep(3000);
    await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.MainActivity']);
    await want('boot', true, seconds: 60);
    await shot('light-launch-boot-connected', settleMs: 1500);
    // 连 → 断 → 再连 with the 首页 button (starts from connected)
    if ((await status())['running'] != true) {
      await cmd('connect');
      await waitRunning(true, seconds: 60);
    }
    r['home-cycle-start'] = await status();
    await tapHomeConnect();
    await want('home-cycle', false, seconds: 30);
    await tapHomeConnect();
    await want('home-cycle', true, seconds: 60);
    await shot('light-launch-home-reconnected', settleMs: 2000);
    // none of this may count as failed starts (安全模式) — every path above connected
    final h = await cmd('health');
    r['health'] = h;
    if (h.contains('"safeMode":true')) failures.add('launch paths: 安全模式 entered: $h');
  } catch (e) {
    r['error'] = '$e';
    failures.add('launch paths: $e');
  }
  return r;
}

/// 1.35.2 #11：弱网场景（手动「穿云 Android e2e」默认跑；MUSE_E2E_WEAK=0 关掉）。每个场景之后 VPN 必须还在（或自己连回来），
/// 隧道里的测试流量必须重新流动、首页速度不为 0，且不能闪退（run_e2e.sh 查 logcat）。
/// - 丢包：主机 lo 上 netem 只对节点端口 11080–11087 丢包 + 延迟（tool/emulator/netem.sh），adb 不受影响；
/// - 断网恢复：飞行模式开 12 s 再关；
/// - 切节点中途：流量进行中切到另一个节点；
/// - Wi‑Fi ↔ 移动网络：关 Wi‑Fi（模拟器回落到模拟的移动网络）再开。
bool get weakNetEnabled => Platform.environment['MUSE_E2E_WEAK'] != '0';

Future<ProcessResult> netem(List<String> args) => Process.run('bash', ['tool/emulator/netem.sh', ...args]);

/// 弱网下的一段流量：比正常阶段宽松（丢包时吞吐会降），但必须真的流过节点、首页速度出现过非 0、App 计数不为 0。
Future<Map<String, Object?>> weakPhase(String name, int seconds, {Future<void> Function()? afterStart, int minNodeBytes = 256 * 1024}) async {
  final before = jsonDecode(await cmd('stats')) as Map<String, dynamic>;
  final nodesBefore = await nodeCountersSafe();
  final proc = await Process.start('adb', ['shell', loopFor(sinkIp)]);
  if (afterStart != null) await afterStart();
  var maxDown = 0, zeroRun = 0, worstZeroRun = 0;
  final samples = <String>[];
  for (var i = 0; i < seconds; i++) {
    await sleep(1000);
    final s = jsonDecode(await cmd('stats')) as Map<String, dynamic>;
    final down = s['down'] as int;
    samples.add('${s['up']}/$down');
    if (down > maxDown) maxDown = down;
    if (i >= 3) {
      zeroRun = down <= 0 ? zeroRun + 1 : 0;
      if (zeroRun > worstZeroRun) worstZeroRun = zeroRun;
    }
  }
  await stopTraffic(proc);
  final after = jsonDecode(await cmd('stats')) as Map<String, dynamic>;
  final nodesAfter = await nodeCountersSafe();
  var nodeDelta = 0;
  if (nodesBefore != null && nodesAfter != null) {
    final b = portBytes(nodesBefore), a = portBytes(nodesAfter);
    for (final k in a.keys) {
      nodeDelta += a[k]! - (b[k] ?? 0);
    }
  }
  final appDown = (after['downTotal'] as int) - (before['downTotal'] as int);
  final r = <String, Object?>{'maxDown': maxDown, 'worstZeroRun': worstZeroRun, 'appDownDelta': appDown, 'nodeDelta': nodeDelta, 'samples': samples};
  results['weak_$name'] = r;
  stdout.writeln('[e2e] weak $name: $r');
  if (nodeDelta < minNodeBytes) failures.add('weak $name: traffic did not recover through the nodes (node bytes $nodeDelta)');
  if (maxDown <= 0) failures.add('weak $name: app showed ↓0B/s the whole time');
  if (appDown <= 0) failures.add('weak $name: app counted no download ($appDown B) while the node carried $nodeDelta B');
  // 断流超过 8 s 连续为 0 视为没有恢复（丢包时偶有 1–2 s 的 0 属正常）
  if (worstZeroRun > 8) failures.add('weak $name: speed stayed 0 for $worstZeroRun s in a row');
  return r;
}

Future<bool> stillConnected(String name, {int seconds = 60}) async {
  final ok = await waitRunning(true, seconds: seconds);
  if (!ok) failures.add('weak $name: VPN not running afterwards: ${await status()}');
  final st = await status();
  if ('${st['error']}'.contains('createService')) failures.add('weak $name: createService error: ${st['error']}');
  return ok;
}

/// 1.37.0：节点上见过的目标（CONNECT 的地址与明文 HTTP 的 Host，按端口），合成一个集合。
Set<String> seenHosts(Map<String, dynamic>? c) => {
  for (final m in ((c?['hosts'] as Map<String, dynamic>?) ?? const {}).values) ...(m as Map<String, dynamic>).keys,
};

/// 新出现的目标（after 里次数比 before 多的）。
Set<String> newHosts(Map<String, dynamic>? before, Map<String, dynamic>? after) {
  int n(Map<String, dynamic>? c, String h) {
    var k = 0;
    for (final m in ((c?['hosts'] as Map<String, dynamic>?) ?? const {}).values) {
      k += ((m as Map<String, dynamic>)[h] as int?) ?? 0;
    }
    return k;
  }

  return {for (final h in seenHosts(after)) if (n(after, h) > n(before, h)) h};
}

/// shell（uid 2000，走隧道）发一个明文 HTTP 请求，返回回应开头（最多 300 字节）。
Future<String> shellHttp(String host, {String target = '', int wait = 8, bool v6 = false}) async {
  final to = target.isEmpty ? host : target;
  final r = await adb([
    'shell',
    'printf "GET /e2e HTTP/1.1\\r\\nHost: $host\\r\\nUser-Agent: curl/8\\r\\nConnection: close\\r\\n\\r\\n" | toybox nc ${v6 ? '-6 ' : ''}-w $wait $to 80 2>&1 | head -c 300; true',
  ]);
  return '${r.stdout}'.trim();
}

/// 1.37.0 手动 e2e 新增三步：
///  1. 去广告：广告域名被拦截（shell 拿不到回应，节点上也没出现）、正常域名放行（拿到回应，节点上出现）；
///  2. Gemini 规则：交给内核的规则里 Google 全家走代理、QUIC（UDP 443）拦截、Google IPv6 网段拦截，排在其他规则前；
///     Google 的 IPv6 地址从隧道里连不到节点；
///  3. 经代理真实连一次 Gemini（节点就地回应 gemini.google.com 的数据流），核对应用计数与节点计数一致、目标出现在节点上。
Future<Map<String, Object?>> adAndGemini() async {
  final r = <String, Object?>{};
  try {
    if ((await status())['running'] != true) {
      await cmd('connect');
      await waitRunning(true, seconds: 60);
    }
    // 1. 去广告（默认温和档）
    const ads = ['googleads.g.doubleclick.net', 'pagead2.googlesyndication.com', 'mobads.baidu.com'];
    var before = await nodeCountersSafe();
    final adReplies = <String, String>{for (final h in ads) h: await shellHttp(h, wait: 6)};
    final okReply = await shellHttp('www.example.com', wait: 12);
    var after = await nodeCountersSafe();
    final seen = newHosts(before, after);
    r['adReplies'] = adReplies;
    r['normalReply'] = okReply;
    r['adSeenAtNodes'] = seen.toList();
    for (final h in ads) {
      if (adReplies[h]!.contains('HTTP/1.')) failures.add('adblock: $h was answered (should be blocked): ${adReplies[h]}');
      if (seen.any((s) => s.contains(h))) failures.add('adblock: $h reached a node (should be blocked)');
    }
    if (!okReply.contains('e2e ok')) failures.add('adblock: www.example.com was not let through: $okReply');
    if (!seen.contains('http:www.example.com')) failures.add('adblock: www.example.com did not reach a node (seen: $seen)');

    // 2. Gemini 规则（交给内核的那一份）
    final route = jsonDecode(await cmd('routeRules')) as Map<String, dynamic>;
    final rules = [for (final x in (route['rules'] as List? ?? const [])) x as Map<String, dynamic>];
    int at(String name) => rules.indexWhere((x) => x['name'] == name);
    String js(int i) => i < 0 ? '' : jsonEncode(rules[i]);
    final quic = at('muse:gemini:quic'), v6 = at('muse:gemini:ipv6'), proxy = at('muse:gemini');
    r['geminiRules'] = {'quic': js(quic), 'ipv6': js(v6), 'proxy': js(proxy), 'order': [for (final x in rules) x['name']]};
    if (quic < 0 || !js(quic).contains('udp') || !js(quic).contains('443') || !js(quic).contains('google.com') || !js(quic).contains('block')) {
      failures.add('gemini: QUIC (UDP 443) block rule missing or wrong: ${js(quic)}');
    }
    if (v6 < 0 || !js(v6).contains('2001:4860::/32') || !js(v6).contains('2607:f8b0::/32') || !js(v6).contains('block')) {
      failures.add('gemini: Google IPv6 block rule missing or wrong: ${js(v6)}');
    }
    if (proxy < 0 || !js(proxy).contains('google.com') || !js(proxy).contains('gstatic.com') || !js(proxy).contains('proxy')) {
      failures.add('gemini: proxy rule for Google missing or wrong: ${js(proxy)}');
    }
    for (var i = 0; i < proxy; i++) {
      final n = '${rules[i]['name']}';
      final ok = n == 'builtin:bypassLan' || n.startsWith('muse:gemini') || n.startsWith('muse:blocked') || n.startsWith('muse:exit') || n.startsWith('muse:fakeip');
      if (!ok && jsonEncode(rules[i]).contains('direct')) failures.add('gemini: rule $n sends traffic direct before the Gemini rule');
    }
    // Google 的 IPv6 地址：隧道里拦掉，不会到节点
    before = await nodeCountersSafe();
    r['ipv6Reply'] = await shellHttp('www.google.com', target: '2001:4860:4860::8888', wait: 5, v6: true);
    after = await nodeCountersSafe();
    final v6Seen = newHosts(before, after).where((h) => h.contains('2001:4860')).toList();
    r['ipv6SeenAtNodes'] = v6Seen;
    if (v6Seen.isNotEmpty) failures.add('gemini: Google IPv6 address reached a node: $v6Seen');
    if ('${r['ipv6Reply']}'.contains('HTTP/1.')) failures.add('gemini: Google IPv6 address was answered: ${r['ipv6Reply']}');

    // 3. 经代理真实连一次 Gemini，核对节点计数
    final nodes = jsonDecode(await cmd('nodes')) as Map<String, dynamic>;
    r['geminiNode'] = nodes['selected'];
    before = await nodeCountersSafe();
    final phase = await trafficPhase('gemini', loopFor('gemini.google.com'), 12);
    after = await nodeCountersSafe();
    final gSeen = newHosts(before, after);
    r['geminiPhase'] = phase;
    r['geminiSeenAtNodes'] = gSeen.toList();
    if (!gSeen.contains('http:gemini.google.com')) failures.add('gemini: gemini.google.com did not go through a node (seen: $gSeen)');
  } catch (e) {
    r['error'] = '$e';
    failures.add('adblock / gemini: $e');
  }
  return r;
}

Future<Map<String, Object?>> weakNetwork() async {
  final r = <String, Object?>{};
  try {
    if ((await status())['running'] != true) {
      await cmd('connect');
      await waitRunning(true, seconds: 60);
    }
    await cmd('go:home');
    // 1. 丢包 8% + 40 ms
    final on = await netem(['on', '8', '40']);
    r['netemOn'] = '${on.stdout}${on.stderr}'.trim();
    if (on.exitCode != 0) {
      failures.add('weak loss: netem could not be set up: ${r['netemOn']}');
    } else {
      await weakPhase('loss', 20);
      await shot('light-weak-loss', settleMs: 500);
    }
    r['netemOff'] = '${(await netem(['off'])).stdout}'.trim();
    await stillConnected('loss');

    // 2. 断网恢复：飞行模式 12 s
    await adb(['shell', 'cmd', 'connectivity', 'airplane-mode', 'enable']);
    await sleep(12000);
    r['offlineStatus'] = await status();
    await adb(['shell', 'cmd', 'connectivity', 'airplane-mode', 'disable']);
    await sleep(8000);
    if (await stillConnected('offline-recover')) {
      await weakPhase('offline_recover', 15);
      await shot('light-weak-offline-recovered', settleMs: 500);
    }

    // 3. 切节点中途
    await weakPhase('switch_mid', 16, afterStart: () async {
      await sleep(5000);
      r['switchMid'] = await cmd('select:🇯🇵 日本 02');
    });
    await stillConnected('switch-mid');
    final nodes = jsonDecode(await cmd('nodes')) as Map<String, dynamic>;
    r['selectedAfterSwitch'] = nodes['selected'];
    if (!'${nodes['selected']}'.contains('日本 02')) failures.add('weak switch-mid: selected node is ${nodes['selected']}, not 日本 02');

    // 4. Wi‑Fi → 移动网络 → Wi‑Fi
    await adb(['shell', 'svc', 'wifi', 'disable']);
    await sleep(8000);
    r['onMobile'] = '${(await adb(['shell', 'dumpsys connectivity | grep -m1 "Active default network"'])).stdout}'.trim();
    if (await stillConnected('to-mobile')) await weakPhase('on_mobile', 12);
    await adb(['shell', 'svc', 'wifi', 'enable']);
    await sleep(10000);
    r['backOnWifi'] = '${(await adb(['shell', 'dumpsys connectivity | grep -m1 "Active default network"'])).stdout}'.trim();
    if (await stillConnected('to-wifi')) await weakPhase('back_on_wifi', 12);
    await cmd('select:lowest');
  } catch (e) {
    r['error'] = '$e';
    failures.add('weak network: $e');
  } finally {
    await netem(['off']);
    await adb(['shell', 'cmd', 'connectivity', 'airplane-mode', 'disable']);
    await adb(['shell', 'svc', 'wifi', 'enable']);
  }
  return r;
}

Future<void> main() async {
  out.createSync(recursive: true);
  driver = await FlutterDriver.connect(timeout: const Duration(minutes: 3));
  await driver.waitUntilFirstFrameRasterized();
  for (var i = 0; i < 60; i++) {
    final r = await driver.requestData('ready');
    if (r == 'ok') break;
    await sleep(1000);
  }
  // the CI host grants what a user would tap through: VPN consent and notifications
  await adb(['shell', 'appops', 'set', pkg, 'ACTIVATE_VPN', 'allow']);
  await adb(['shell', 'pm', 'grant', pkg, 'android.permission.POST_NOTIFICATIONS']);
  await cmd('prefs');

  // disconnected home, both themes
  await nightMode(false);
  await cmd('theme:light');
  await cmd('go:home');
  await shot('light-00-home-disconnected', settleMs: 3000);
  await nightMode(true);
  await cmd('theme:black');
  await shot('black-00-home-disconnected', settleMs: 2500);
  await nightMode(false);
  await cmd('theme:light');

  // 1.16.0 B10: a new install (the emulator's is fresh) opens with the 「欢迎使用穿云」 guide …
  try {
    await driver.waitFor(find.byValueKey('first_guide_sheet'), timeout: const Duration(seconds: 15));
    results['firstGuideShown'] = true;
  } catch (e) {
    results['firstGuideShown'] = false;
    failures.add('first-run guide: not shown on a new install: $e');
  }

  final added = await cmd('addProfile:$profile');
  results['addProfile'] = added;
  stdout.writeln('[e2e] addProfile -> $added');
  // … and closes by itself once a subscription is added another way (e2e #20: it stayed open over
  // 首页 and every tap on home_connect_switch timed out)
  try {
    await driver.waitForAbsent(find.byValueKey('first_guide_sheet'), timeout: const Duration(seconds: 15));
    results['firstGuideClosed'] = true;
  } catch (e) {
    results['firstGuideClosed'] = false;
    failures.add('first-run guide: still open after a subscription was added: $e');
  }

  await cmd('connect');
  final connected = await waitRunning(true, seconds: 90);
  results['connected'] = connected;
  results['statusAfterConnect'] = await status();
  if (!connected) failures.add('VPN did not connect: ${results['statusAfterConnect']}');
  await sleep(10000); // first node tests

  if (connected) {
    // 2: speeds while another app's traffic goes through the tunnel
    final nc = await adb(['shell', 'toybox nc --help 2>&1 | head -1; which toybox nc']);
    results['nc'] = '${nc.stdout}'.trim();
    // CN site, direct by rule: recorded only (depends on the runner reaching www.baidu.com)
    await trafficPhase('direct_cn', loopFor('www.baidu.com', path: '/'), 10, proxied: false);
    await cmd('go:home');
    await trafficPhase('proxied', loopFor(sinkIp), 15, shotName: 'light-home-speed-during-traffic');

    // the paths the user takes on a phone: reconnect, switch node, app to background and back
    await cmd('disconnect');
    await waitRunning(false, seconds: 30);
    await cmd('connect');
    if (await waitRunning(true, seconds: 60)) {
      await sleep(4000);
      await trafficPhase('after_reconnect', loopFor(sinkIp), 12, shotName: 'light-home-speed-after-reconnect');
    } else {
      failures.add('reconnect failed');
    }
    results['selectNode'] = await cmd('select:🇭🇰 香港 01');
    await sleep(2000);
    await trafficPhase('after_node_switch', loopFor(sinkIp), 12, expectPort: '11080', shotName: 'light-home-speed-after-node-switch');
    await cmd('select:lowest');
    await sleep(1000);
    await adb(['shell', 'input', 'keyevent', 'KEYCODE_HOME']);
    await sleep(30000);
    await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.MainActivity']);
    await sleep(3000);
    await trafficPhase('after_resume', loopFor(sinkIp), 12, shotName: 'light-home-speed-after-resume');
    // traffic that started while the app was in the background, then the app comes back
    await trafficPhase('after_resume_2', loopFor(sinkIp), 10, shotName: 'light-home-speed-after-resume-2', afterStart: () async {
      await sleep(1500);
      await adb(['shell', 'input', 'keyevent', 'KEYCODE_HOME']);
      await sleep(15000);
      await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.MainActivity']);
      await sleep(2000);
    });

    // 11: how long a full manual node test takes (3 samples + warm-up per node in 1.2.1)
    final timings = <Object?>[];
    for (var i = 0; i < 2; i++) {
      timings.add(jsonDecode(await cmd('urltest')));
      await sleep(2000);
    }
    results['urltest'] = timings;
    results['nodes'] = jsonDecode(await cmd('nodes'));

    // 1.6.0 C9: automation intent — TOGGLE twice flips the connection twice (connected → off → on)
    final toggles = <Object?>[];
    for (final want in [false, true]) {
      await adb(['shell', 'am', 'start', '-a', 'com.chuanyun.app.action.TOGGLE', '-p', pkg]);
      final ok = await waitRunning(want, seconds: 45);
      toggles.add({'want': want, 'ok': ok});
      if (!ok) failures.add('TOGGLE intent did not switch to running=$want');
    }
    results['toggleIntent'] = toggles;
    // 1.12.0: launcher shortcuts open 穿云 with chuanyun://mode / speedtest; the app must stay up
    final shortcuts = <Object?>[];
    for (final link in ['chuanyun://mode', 'chuanyun://mode', 'chuanyun://speedtest']) {
      await adb(['shell', 'am', 'start', '-a', 'android.intent.action.VIEW', '-d', link, '-p', pkg]);
      await sleep(4000);
      final pid = '${(await adb(['shell', 'pidof', pkg])).stdout}'.trim();
      shortcuts.add({'link': link, 'alive': pid.isNotEmpty});
      if (pid.isEmpty) failures.add('$link: app is not running afterwards');
    }
    results['shortcuts'] = shortcuts;
    await adb(['shell', 'am', 'start', '-n', '$pkg/com.hiddify.hiddify.MainActivity']);
    await sleep(2000);

    // 1.12.1 regression「意外失败 / createService - null」: the user's path — VLESS node, rule mode,
    // tap the home connect button — after a failed widget / quick-tile start left the background
    // core (17079) open with the service stopped. Before the fix every connect then failed.
    results['stale-bg-core'] = await staleBgCoreThenTapHomeConnect();
    // 1.13.0: 小组件 / 快捷开关 / 开机自启 and 连 → 断 → 再连
    results['launch-paths'] = await launchPaths();
    // 1.37.0：去广告拦截 / 放行、Gemini 规则（走代理、QUIC 与 IPv6 拦截）、经代理真实连接并核对节点计数
    results['adblock-gemini'] = await adAndGemini();
    // 1.35.2 #11：弱网（丢包、断网恢复、切节点中途、Wi‑Fi ↔ 移动网络）
    if (weakNetEnabled) results['weak-network'] = await weakNetwork();
  }

  results['pickApps'] = await cmd('pickApps:com.android.chrome,com.google.android.youtube,com.google.android.apps.maps,'
      'com.android.settings,com.android.contacts,com.google.android.calendar,com.android.camera2,com.google.android.deskclock');
  await pages('light');
  await nightMode(true);
  await cmd('theme:black');
  await pages('black');
  // 1.39.0：主题风格「飞行仪表台」的首页与节点页能渲染出来（深色系统下），再切回经典
  results['flight-theme'] = await flightTheme();
  // the app's theme, not the system's, decides the icons
  await cmd('theme:light');
  await cmd('go:home');
  await shot('cross-light-app-on-dark-system-home', settleMs: 2500);
  await cmd('go:perAppProxy');
  await shot('cross-light-app-on-dark-system-perAppProxy');
  await nightMode(false);
  await cmd('theme:black');
  await cmd('go:home');
  await shot('cross-black-app-on-light-system-home', settleMs: 2500);
  await cmd('theme:light');

  await cmd('disconnect');
  results['disconnected'] = await waitRunning(false, seconds: 30);
  // 1.17.0: no riverpod assertion may reach the local crash log (首页「上次异常」 showed
  // '_didChangeDependency' in every debug e2e from #16 to #21)
  try {
    final crashLog = await cmd('crashLog');
    File('${out.path}/crash_log.txt').writeAsStringSync(crashLog);
    if (crashLog.contains('package:riverpod/')) {
      failures.add('crash log: riverpod assertion recorded: ${crashLog.split('\n').first}');
    }
  } catch (e) {
    failures.add('crash log: could not read: $e');
  }
  results['failures'] = failures;
  File('${out.path}/results.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  stdout.writeln('[e2e] results: ${jsonEncode(results)}');
  await driver.close();
  exit(failures.isEmpty ? 0 : 1);
}
