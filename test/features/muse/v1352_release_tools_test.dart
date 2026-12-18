// 穿云 1.35.2 #9 发版脚本、#10 APK 体积守门、#11 弱网 e2e、#12 内核上游补丁清单。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../tool/ci/apk_size_gate.dart' as gate;

String _read(String p) => File(p).readAsStringSync();

void main() {
  group('#9 发版脚本 tool/release.py', () {
    test('一条命令按现有门槛串起，顺序固定，支持 --dry-run', () {
      final s = _read('tool/release.py');
      expect(
        s,
        contains('STEPS = ["branch-ci", "windows-smoke", "changelog", "e2e", "main-ff", "tag", "tag-ci", "sha256", "publish", "unlock"]'),
      );
      for (final w in ['--dry-run', '--reuse-e2e', '"force": False', 'make_latest', 'docs/LOCK-rel-', '.sha256', 'digest', 'Smoke test', 'recovery']) {
        expect(s, contains(w), reason: w);
      }
      // 不强推、不改签名 / 仓库
      expect(s, isNot(contains('"force": True')));
      expect(s, isNot(contains('chuanyun-release.p12')));
    });

    test('自测：dry-run 不发任何写请求；真实流程按顺序执行；门槛不过即停', () async {
      final py = await Process.run('python3', ['--version']).then((r) => r.exitCode == 0).catchError((_) => false);
      if (!py) {
        markTestSkipped('没有 python3');
        return;
      }
      final r = await Process.run('python3', ['tool/release.py', '--self-test'], environment: {'PYTHONIOENCODING': 'utf-8'});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect('${r.stdout}', contains('self-test ok'));
    });
  });

  group('#10 APK 体积守门', () {
    final releases = [
      {'tag_name': 'v1.35.2', 'draft': true, 'prerelease': false, 'published_at': null, 'assets': []},
      {'tag_name': 'v1.35.1', 'draft': false, 'prerelease': false, 'published_at': '2026-12-18T03:33:00Z', 'assets': [
        {'name': 'Chuanyun-Android-arm64.apk', 'size': 1000000},
        {'name': 'Chuanyun-Android-armeabi-v7a.apk', 'size': 2000000},
      ]},
      {'tag_name': 'v1.35.1-rc1', 'draft': false, 'prerelease': true, 'published_at': '2026-12-18T05:00:00Z', 'assets': []},
      {'tag_name': 'v1.35.0', 'draft': false, 'prerelease': false, 'published_at': '2026-12-17T18:49:00Z', 'assets': []},
    ];

    test('上一版 = 最新的已发布正式版，排除草稿、预发布和本次 tag', () {
      expect(gate.musePreviousRelease(releases)!['tag_name'], 'v1.35.1');
      expect(gate.musePreviousRelease(releases, currentRef: 'v1.35.1')!['tag_name'], 'v1.35.0');
      expect(gate.musePreviousRelease(const []), isNull);
    });

    test('各架构不超过上一版 +5%；正好 5% 通过，多 1 字节失败；读不到就跳过', () {
      final prev = gate.museReleaseAssetSizes(gate.musePreviousRelease(releases)!);
      final checks = gate.museCheckApkSizes({
        'Chuanyun-Android-arm64.apk': 1050000,
        'Chuanyun-Android-armeabi-v7a.apk': 2100001,
        'Chuanyun-Android-x86_64.apk': 3000000,
      }, prev);
      expect([for (final c in checks) c.verdict], [gate.MuseSizeVerdict.ok, gate.MuseSizeVerdict.tooBig, gate.MuseSizeVerdict.skipped]);
      expect(gate.museCheckApkSizes({'Chuanyun-Android-arm64.apk': 9}, null).single.verdict, gate.MuseSizeVerdict.skipped);
      expect(checks[1].line, contains('超过上一版'));
    });

    test('Android CI 在收齐三个架构后跑守门（读不到只警告）', () {
      final wf = _read('.github/workflows/muse-android.yml');
      expect(wf, contains('run: dart run tool/ci/apk_size_gate.dart out'));
      expect(wf.indexOf('apk_size_gate.dart'), greaterThan(wf.indexOf('Chuanyun-Android-x86_64.apk')));
      expect(_read('tool/ci/apk_size_gate.dart'), contains('::warning title=APK 体积守门::'));
      // 原有的绝对上限仍在
      expect(_read('tool/ci/collect_apk.sh'), contains('83886080'));
    });
  });

  group('#11 弱网 e2e', () {
    test('手动 e2e 有弱网开关（默认开），四个场景都在', () {
      final wf = _read('.github/workflows/muse-android-e2e.yml');
      expect(wf, contains('weak_net:'));
      expect(wf, contains('MUSE_E2E_WEAK:'));
      final host = _read('test_driver/muse_e2e_test.dart');
      for (final w in ["weakPhase('loss'", "weakPhase('offline_recover'", "weakPhase('switch_mid'", "weakPhase('on_mobile'", "weakPhase('back_on_wifi'",
          'airplane-mode', "'svc', 'wifi', 'disable'", "netem(['on'", "results['weak-network']"]) {
        expect(host, contains(w), reason: w);
      }
      // 原有检查一条不少
      for (final w in ["trafficPhase('proxied'", "trafficPhase('after_reconnect'", "trafficPhase('after_node_switch'", 'launchPaths()', 'staleBgCoreThenTapHomeConnect()']) {
        expect(host, contains(w), reason: w);
      }
    });

    test('丢包只作用于测试节点端口，且无论结果都会还原', () {
      final sh = _read('tool/emulator/netem.sh');
      expect(sh, contains('match ip sport 11080 0xfff8'));
      expect(sh, contains('match ip dport 11080 0xfff8'));
      expect(sh, contains('netem loss'));
      final run = _read('tool/emulator/run_e2e.sh');
      expect(run, contains('bash tool/emulator/netem.sh off'));
      expect(run, contains('airplane-mode disable'));
      expect(_read('test_driver/muse_e2e_test.dart'), contains("await netem(['off']);"));
    });
  });

  group('#12 内核上游补丁清单', () {
    test('只列清单，不换内核', () {
      final doc = _read('docs/core-upstream-1.35.2.md');
      for (final w in ['不换内核', 'hiddify-core', 'sing-box', 'v1.15.0-alpha.7', 'dbf3ffbf', '96580534']) {
        expect(doc, contains(w), reason: w);
      }
      expect(_read('dependencies.properties'), contains('muse.core.version=5.0.0-chuanyun.25'));
    });
  });
}
