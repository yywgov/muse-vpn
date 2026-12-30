// 穿云 1.35.1 需求 13：导入不能失败（logic/import_rescue.dart）。
// 每种格式一组解析测试 + 一组兜底测试（坏节点跳过、说明原因、有能用的节点就一定导入），
// 外加畸形样本的模糊测试：任何输入都不抛异常；里面有一个能用的节点，结果就一定 ok。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/import_file.dart';
import 'package:hiddify/features/muse/logic/import_rescue.dart';
import 'package:hiddify/features/muse/logic/sub_tools.dart';

String b64(String s) => base64.encode(utf8.encode(s));
String b64url(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');

final vmessJson = {'v': '2', 'ps': '香港 01', 'add': 'hk.example.com', 'port': '443', 'id': 'b831381d-6324-4d53-ad4f-8cda48b30811', 'aid': '0', 'net': 'ws', 'tls': 'tls'};
final vmess = 'vmess://${b64(jsonEncode(vmessJson))}';
const vless = 'vless://b831381d-6324-4d53-ad4f-8cda48b30811@jp.example.com:443?security=reality&sni=www.example.com&fp=chrome&pbk=abc&type=tcp#%E4%B8%9C%E4%BA%AC%2002';
const trojan = 'trojan://passw0rd@sg.example.com:443?sni=sg.example.com#新加坡 03';
final ssLegacy = 'ss://${b64('aes-256-gcm:pass@us.example.com:8388')}#US';
final ssSip002 = 'ss://${b64url('chacha20-ietf-poly1305:pass')}@de.example.com:8388#法兰克福';
const ssPlain = 'ss://2022-blake3-aes-128-gcm:a2V5@fr.example.com:443#巴黎';
final ssr = 'ssr://${b64url('kr.example.com:8989:auth_aes128_md5:aes-256-cfb:tls1.2_ticket_auth:${b64url('pass')}/?remarks=${b64url('首尔')}')}';
const hy2 = 'hysteria2://pass@tw.example.com:443?sni=tw.example.com&insecure=1#台北';
const hy2MultiPort = 'hy2://pass@tw2.example.com:443,20000-30000/?obfs=salamander#多端口';
const hy2NoPort = 'hy2://pass@tw3.example.com/?sni=a#无端口';
const hysteria = 'hysteria://hy.example.com:36712?protocol=udp&auth=pass&upmbps=50&downmbps=100#hy1';
const tuic = 'tuic://b831381d-6324-4d53-ad4f-8cda48b30811:pass@tuic.example.com:443?congestion_control=bbr&alpn=h3#TUIC';
const anytls = 'anytls://pass@any.example.com:443?sni=any.example.com#AnyTLS';
const socks = 'socks5://user:pass@socks.example.com:1080#Socks';
const wg = 'wireguard://cHJpdmF0ZWtleQ@wg.example.com:51820?publickey=cHVi&address=10.0.0.2/32#WG';

final allLinks = [vmess, vless, trojan, ssLegacy, ssSip002, ssPlain, ssr, hy2, hy2MultiPort, hy2NoPort, hysteria, tuic, anytls, socks, wg];

const yamlSub = '''
mixed-port: 7890
mode: rule
proxies:
  - name: "香港 01"
    type: ss
    server: hk.example.com
    port: 8388
    cipher: aes-256-gcm
    password: "p"
  - {name: 东京 02, type: vmess, server: jp.example.com, port: 443, uuid: b831381d-6324-4d53-ad4f-8cda48b30811, alterId: 0, cipher: auto}
  - name: 新加坡 03
    type: trojan
    server: sg.example.com
    port: 443
    password: p
    ws-opts:
      path: /ws
      headers:
        Host: sg.example.com
  - name: 台北
    type: hysteria2
    server: tw.example.com
    port: 443
    password: p
proxy-groups:
  - name: 节点选择
    type: select
    proxies:
      - 香港 01
      - 东京 02
rules:
  - MATCH,节点选择
''';

const singbox = '''
{
  "log": {"level": "warn"},
  "outbounds": [
    {"type": "selector", "tag": "select", "outbounds": ["hk", "jp", "bad"], "default": "bad"},
    {"type": "vless", "tag": "jp", "server": "jp.example.com", "server_port": 443, "uuid": "b831381d-6324-4d53-ad4f-8cda48b30811"},
    {"type": "shadowsocks", "tag": "hk", "server": "hk.example.com", "server_port": 8388, "method": "aes-256-gcm", "password": "p"},
    {"type": "direct", "tag": "direct"}
  ]
}
''';

void main() {
  group('归一与识别', () {
    test('去 BOM、零宽字符、不换行空格，统一换行', () {
      expect(museCleanImportText('\uFEFF  vless://a@b:1\u200B\r\n  trojan://p@c:2\u00A0 \r\n\n'), 'vless://a@b:1\n  trojan://p@c:2');
    });

    test('整段只是订阅地址（可带一行说明）→ 当订阅链接；有节点链接或配置时不当', () {
      expect(museImportUrl('\uFEFFhttps://sub.example.com/api/v1/client/subscribe?token=abc\n'), 'https://sub.example.com/api/v1/client/subscribe?token=abc');
      expect(museImportUrl('订阅地址：https://sub.example.com/s/abc。'), 'https://sub.example.com/s/abc');
      expect(museImportUrl('$trojan\nhttps://sub.example.com/s/abc'), isNull);
      expect(museImportUrl('https://a.example.com/1\nhttps://b.example.com/2'), isNull);
      expect(museImportUrl(yamlSub), isNull);
      expect(museImportUrl('{"outbounds": []}'), isNull);
    });
  });

  group('单条分享链接（各协议）', () {
    for (final l in allLinks) {
      test('${l.split('://').first}：能识别、能导入', () {
        expect(museLinkProblem(l), isNull, reason: l);
        final r = museRescueImport(l);
        expect(r.ok, isTrue, reason: '${r.error}');
        expect(r.imported, 1);
        expect(r.skipped, isEmpty);
      });
    }

    test('名字：#后面那段解码；vmess 读 ps', () {
      expect(museLinkName(vless), '东京 02');
      expect(museLinkName(vmess), '香港 01');
      expect(museLinkName('trojan://p@h:1'), 'trojan 节点');
    });

    test('坏链接各有中文原因', () {
      expect(museLinkProblem('vless://uuid@:443'), '缺少服务器地址');
      expect(museLinkProblem('vless://uuid@host'), '缺少端口');
      expect(museLinkProblem('trojan://p@host:99999'), '端口无效');
      expect(museLinkProblem('vmess://%%%%'), isNotNull);
      expect(museLinkProblem('ss://@@@'), isNotNull);
      expect(museLinkProblem('ssr://abc'), isNotNull);
      expect(museLinkProblem('vmess://${b64(jsonEncode({...vmessJson, 'add': ''}))}'), '缺少服务器地址');
    });
  });

  group('节点链接列表 / Base64 订阅', () {
    final list = allLinks.join('\n');
    test('一行一条：原样交给内核', () {
      // 1.42.0：socks5:// 要改写成内核认的 socks://（账号原样），所以这里用不含 socks5 的列表看「原样」
      final plain = allLinks.where((l) => l != socks).join('\n');
      final r = museRescueImport(plain);
      expect(r.ok, isTrue);
      expect(r.imported, allLinks.length - 1);
      expect(r.changed, isFalse);
      expect(r.format, MuseSubFormat.links);
    });

    test('1.42.0：含 socks5:// 时改写为 socks://，账号保留，其余原样', () {
      final r = museRescueImport(list);
      expect(r.ok, isTrue);
      expect(r.imported, allLinks.length);
      expect(r.changed, isTrue);
      expect(r.body, contains('socks://user:pass@socks.example.com:1080#Socks'));
      expect(r.body, isNot(contains('socks5://')));
      for (final l in allLinks.where((l) => l != socks)) {
        expect(r.body, contains(l));
      }
    });

    for (final (name, enc) in [
      ('标准', b64(list)),
      ('URL 安全、缺填充', b64url(list)),
      ('每 76 字符换行', b64(list).replaceAllMapped(RegExp('.{76}'), (m) => '${m[0]}\n')),
      ('前后有空白和 BOM', '\uFEFF\n  ${b64(list)}  \n'),
      ('套了两层', b64(b64(list))),
    ]) {
      test('Base64（$name）：全部识别', () {
        final r = museRescueImport(enc);
        expect(r.ok, isTrue, reason: '${r.error}');
        expect(r.imported, allLinks.length);
      });
    }

    test('Base64 里全是好节点：原样交给内核（兼容内核也能直接读）', () {
      final enc = b64(allLinks.where((l) => l != socks).join('\n')); // 1.42.0：socks5 会被改写，见上
      final r = museRescueImport(enc);
      expect(r.body, enc);
      expect(r.format, MuseSubFormat.base64);
    });

    test('兜底：坏节点跳过并说明原因，其余照常导入；开头的订阅信息行保留', () {
      final body = ['#profile-title: 我的订阅', 'STATUS=剩余:10GB', vless, 'vless://uuid@:443#坏1', trojan, 'trojan://p@host:70000#坏2', 'vmess://不是base64#坏3'].join('\n');
      for (final input in [body, b64(body)]) {
        final r = museRescueImport(input);
        expect(r.ok, isTrue);
        expect(r.imported, 2);
        expect(r.skipped.map((s) => s.name), ['坏1', '坏2', '坏3']);
        expect(r.skipped.first.reason, '缺少服务器地址');
        expect(r.body, startsWith('#profile-title: 我的订阅\nSTATUS=剩余:10GB\n'));
        expect(r.body, isNot(contains('坏')));
        expect(museImportSummary(r), startsWith('已导入 2 个，跳过 3 个（'));
      }
    });

    test('纯文本里夹着链接（聊天记录、表格）：摘出来导入', () {
      final text = '朋友发来的节点：$trojan，还有一个\n备用→$hy2。\n| 名称 | 链接 |\n| a | $vless |';
      final r = museRescueImport(text);
      expect(r.ok, isTrue);
      expect(r.imported, 3);
      expect(r.changed, isTrue);
      // 夹在文字里时链接到空白为止（名字里的空格之后的部分会丢，节点本身照常导入）
      expect(r.body!.split('\n').map((l) => l.split('#').first), [trojan, hy2, vless].map((l) => l.split('#').first));
    });

    test('全是坏节点：报「都无法使用」并列原因', () {
      final r = museRescueImport('vless://uuid@:443#a\ntrojan://p@h:0#b');
      expect(r.ok, isFalse);
      expect(r.error, startsWith('找到 2 个节点，但都无法使用（'));
    });
  });

  group('通用订阅格式（YAML）', () {
    test('完整订阅：原样交给内核，数出 4 个节点（块式与流式条目都认）', () {
      final r = museRescueImport(yamlSub);
      expect(r.ok, isTrue);
      expect(r.format, MuseSubFormat.clash);
      expect(r.imported, 4);
      expect(r.changed, isFalse);
    });

    test('Base64 包着的 YAML 也认', () {
      final r = museRescueImport(b64(yamlSub));
      expect(r.ok, isTrue);
      expect(r.imported, 4);
    });

    test('兜底：缺地址 / 缺端口 / 端口无效 / 缺类型的条目跳过，其余保留（分组、规则不动）', () {
      final bad = yamlSub.replaceFirst('proxy-groups:', '''
  - name: 坏-无地址
    type: ss
    port: 1
  - {name: 坏-端口, type: vmess, server: x.example.com, port: 0}
  - name: 坏-无类型
    server: y.example.com
    port: 443
proxy-groups:''');
      final r = museRescueImport(bad);
      expect(r.ok, isTrue);
      expect(r.imported, 4);
      expect(r.skipped.map((s) => '${s.name}|${s.reason}'), ['坏-无地址|缺少服务器地址', '坏-端口|端口无效', '坏-无类型|缺少类型']);
      expect(r.body, isNot(contains('坏-')));
      expect(r.body, contains('proxy-groups:'));
      expect(r.body, contains('MATCH,节点选择'));
      expect(museRescueImport(r.body!).skipped, isEmpty, reason: '整理后的内容再读一遍是干净的');
    });

    test('只有节点条目、没写 proxies: 的片段也认', () {
      const frag = '- {name: a, type: ss, server: a.example.com, port: 1, cipher: aes-128-gcm, password: p}\n- {name: b, type: trojan, server: b.example.com, port: 443, password: p}';
      final r = museRescueImport(frag);
      expect(r.ok, isTrue);
      expect(r.imported, 2);
      expect(r.body, startsWith('proxies:\n'));
      const single = 'name: 单个\ntype: trojan\nserver: c.example.com\nport: 443\npassword: p';
      final r2 = museRescueImport(single);
      expect(r2.ok, isTrue, reason: r2.error);
      expect(r2.imported, 1);
    });

    test('proxies 为空：内容为空', () {
      final r = museRescueImport('proxies: []\nrules: []');
      expect(r.ok, isFalse);
    });
  });

  group('JSON 配置', () {
    test('完整配置：好的原样交给内核', () {
      final good = singbox.replaceFirst(', "bad"], "default": "bad"', ']');
      final r = museRescueImport(good);
      expect(r.ok, isTrue);
      expect(r.format, MuseSubFormat.singBox);
      expect(r.imported, 2);
      expect(r.changed, isFalse);
    });

    test('兜底：坏节点跳过，分组里对它的引用和默认值一并去掉', () {
      final withBad = singbox.replaceFirst('{"type": "direct"', '{"type": "trojan", "tag": "bad", "server": "", "server_port": 443},\n    {"type": "direct"');
      final r = museRescueImport(withBad);
      expect(r.ok, isTrue);
      expect(r.imported, 2);
      expect(r.skipped.single.toString(), 'bad：缺少服务器地址');
      final doc = jsonDecode(r.body!) as Map;
      final sel = (doc['outbounds'] as List).first as Map;
      expect(sel['outbounds'], ['hk', 'jp']);
      expect(sel.containsKey('default'), isFalse);
      expect(doc['log'], isNotNull, reason: '其余配置不动');
    });

    test('只有节点数组 / 单个节点对象：包成完整配置', () {
      const arr = '[{"type": "vless", "tag": "a", "server": "a.example.com", "server_port": 443, "uuid": "x"}]';
      final r = museRescueImport(arr);
      expect(r.ok, isTrue);
      expect((jsonDecode(r.body!) as Map)['outbounds'], hasLength(1));
      final r2 = museRescueImport('{"type": "trojan", "tag": "b", "server": "b.example.com", "server_port": 443, "password": "p"}');
      expect(r2.ok, isTrue);
      expect(r2.imported, 1);
    });

    test('旧式 vmess 分享 JSON → vmess 链接', () {
      final r = museRescueImport(jsonEncode(vmessJson));
      expect(r.ok, isTrue);
      expect(r.body, startsWith('vmess://'));
    });

    test('SIP008', () {
      final r = museRescueImport('{"version": 1, "servers": [{"server": "a.example.com", "server_port": 8388, "method": "aes-256-gcm", "password": "p"}]}');
      expect(r.ok, isTrue);
      expect(r.format, MuseSubFormat.sip008);
    });
  });

  group('失败时的中文原因', () {
    test('空内容 / 只有空白和零宽字符', () {
      expect(museRescueImport('').error, MuseImportText.empty);
      expect(museRescueImport(' \u200B\uFEFF \n ').error, MuseImportText.empty);
    });

    test('格式不明', () {
      expect(museRescueImport('这是一段普通文字，没有节点').error, MuseImportText.unknown);
      expect(museRescueImport('{"hello": 1}').error, MuseImportText.unknown);
    });

    test('下载到网页', () {
      expect(museRescueImport('<!DOCTYPE html><html><body>登录</body></html>').error, MuseImportText.webPage);
    });

    test('原因与提示里不出现其他软件的名字，只说「通用订阅格式」', () {
      final texts = [MuseImportText.empty, MuseImportText.unknown, MuseImportText.webPage, MuseImportText.allBad(1, const [MuseSkippedNode('a', '缺少端口')])];
      for (final t in texts) {
        expect(t, isNot(matches(RegExp('clash|sing-box|v2ray|mihomo|shadowrocket', caseSensitive: false))));
      }
      expect(MuseImportText.unknown, contains('通用订阅格式'));
      expect(MuseSubFormat.clash.title, '通用订阅格式');
      expect(MuseSubFormat.singBox.title, 'JSON 配置');
      final src = File('lib/features/muse/logic/import_rescue.dart').readAsStringSync();
      final literals = RegExp(r"'[^'\n]*[\u4e00-\u9fff][^'\n]*'").allMatches(src).map((m) => m[0]!);
      for (final l in literals) {
        expect(l, isNot(matches(RegExp('clash|sing-box|v2ray|mihomo', caseSensitive: false))), reason: l);
      }
    });
  });

  group('内核兜底（分半重试）', () {
    test('拆成单位：YAML 条目 / 链接 / JSON 节点，拼回去还能读', () {
      final y = museImportUnits(yamlSub)!;
      expect(y.units, hasLength(4));
      expect(museRescueImport(y.build(y.units)).imported, 4);
      final l = museImportUnits(b64(allLinks.join('\n')))!;
      expect(l.units, hasLength(allLinks.length));
      final j = museImportUnits(singbox)!;
      expect(j.names, ['jp', 'hk']);
      expect(museRescueImport(j.build(j.units)).imported, 2);
    });

    test('内核只认其中一部分：找出能用的全部节点', () async {
      for (final bad in [<int>{}, {3}, {0, 9}, {1, 2, 3, 4, 5, 6, 7, 8, 10}, {for (var i = 0; i < 20; i++) i}..remove(13)]) {
        final got = await museKeepWorking(20, (idx) async => idx.every((i) => !bad.contains(i)));
        expect(got, [for (var i = 0; i < 20; i++) if (!bad.contains(i)) i], reason: '$bad');
      }
    });

    test('检查次数有上限', () async {
      var calls = 0;
      await museKeepWorking(200, (idx) async {
        calls++;
        return idx.length == 1 && idx.single.isEven;
      }, budget: 30);
      expect(calls, 30);
    });
  });

  group('模糊测试：畸形输入不抛异常；有一个能用的节点就一定导入', () {
    test('随机截断、插入垃圾、混排', () {
      final rnd = Random(1351);
      const junk = ['\u200B', '\uFEFF', '\r\n', '  ', '%%', '://', '#', '@', '{', '- ', 'proxies:', '====', '中文', '\t'];
      for (var round = 0; round < 400; round++) {
        final parts = <String>[];
        final n = 1 + rnd.nextInt(6);
        for (var i = 0; i < n; i++) {
          final l = allLinks[rnd.nextInt(allLinks.length)];
          parts.add(rnd.nextBool() ? l.substring(0, rnd.nextInt(l.length)) : '${junk[rnd.nextInt(junk.length)]}$l'.replaceAll('://', rnd.nextInt(5) == 0 ? ':/' : '://'));
        }
        final good = allLinks[rnd.nextInt(allLinks.length)];
        final withGood = [...parts..insert(rnd.nextInt(parts.length + 1), good)].join(rnd.nextBool() ? '\n' : ' ');
        for (final input in [withGood, b64(withGood), parts.join('\n')]) {
          late MuseImportResult r;
          expect(() => r = museRescueImport(input), returnsNormally);
          if (input != parts.join('\n')) {
            expect(r.ok, isTrue, reason: '有能用的节点却没导入：$input → ${r.error}');
            expect(r.imported, greaterThanOrEqualTo(1));
          }
        }
      }
    });

    test('随机字节不抛异常', () {
      final rnd = Random(7);
      for (var i = 0; i < 300; i++) {
        final s = String.fromCharCodes(List.generate(rnd.nextInt(200), (_) => rnd.nextInt(0x3000)));
        expect(() => museRescueImport(s), returnsNormally);
        expect(() => museImportUnits(s), returnsNormally);
        expect(() => museImportUrl(s), returnsNormally);
      }
    });
  });

  group('落到文件与接线', () {
    test('临时文件：整理后写回、记住原文；内核只认一部分时记下跳过原因', () async {
      final dir = Directory.systemTemp.createTempSync('v1351');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/sub.tmp');
      final body = '\uFEFF$trojan\nvless://uuid@:443#坏\n$hy2';
      f.writeAsStringSync(b64(body));
      final r = await museRescueTempFile(f.path);
      expect(r.ok, isTrue);
      expect(f.readAsStringSync(), '$trojan\n$hy2');
      expect(museRescueRecord(f.path)!.original, b64(body));
      expect(museLastImport, same(r));
      final units = museImportUnits(f.readAsStringSync())!;
      museNoteCoreKept(units, [1]);
      expect(museLastImport!.imported, 1);
      expect(museLastImport!.skipped.map((e) => e.reason), ['缺少服务器地址', '内核无法识别']);
      expect(museImportSummary(museLastImport!), '已导入 1 个，跳过 2 个（缺少服务器地址；内核无法识别）');
      museForgetRescue(f.path);
      expect(museRescueRecord(f.path), isNull);
      // 读不了的文件：当作空，不抛异常
      expect((await museRescueTempFile('${dir.path}/none')).error, MuseImportText.empty);
    });

    test('下载换 UA 的顺序：设置里的先用，最多四次', () {
      expect(museImportUserAgentOrder('auto'), ['auto', 'clash', 'v2ray', 'singbox']);
      expect(museImportUserAgentOrder('v2ray'), ['v2ray', 'auto', 'clash', 'singbox']);
      expect(museImportUserAgentOrder('shadowrocket'), hasLength(4));
    });

    test('接线：粘贴先归一并认订阅地址；下载 / 粘贴后整理；内核拒收时原文 → 分半重试；成功提示带跳过原因', () {
      final notifier = File('lib/features/profile/notifier/profile_notifier.dart').readAsStringSync();
      expect(notifier, contains('museCleanImportText(rawInput)'));
      expect(notifier, contains('museImportUrl(cleaned)'));
      expect(notifier, contains('museImportSummary(report)'));
      final parser = File('lib/features/profile/data/profile_parser.dart').readAsStringSync();
      expect('museRescueTempFile('.allMatches(parser).length, greaterThanOrEqualTo(2), reason: '粘贴与下载两处都整理');
      expect(parser, contains('museImportUserAgentOrder('));
      final repo = File('lib/features/profile/data/profile_repository.dart').readAsStringSync();
      expect(repo, contains('museKeepWorking('));
      expect(repo, contains('record.original'));
      expect(repo, isNot(contains('return _coreValidate(path, tempPath, profileOverride, debug);')), reason: '都走 _rescuedValidate');
      // 订阅同步只增不删：失败时放回上次的好内容（_keepOnFailure）、更新内容骤减拦下（_guardUpdate）仍在
      expect(repo, contains('_keepOnFailure('));
      expect(repo, contains('_guardUpdate('));
    });
  });
}
