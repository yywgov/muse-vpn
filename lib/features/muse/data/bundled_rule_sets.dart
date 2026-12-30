// 穿云 1.2.4 - rule-sets shipped with the app (国内直连 + 有害网站；1.44.0 去广告列表移除). The core loads them from
// <baseDir>/rule-sets/<name>.srs when it has no cached copy (sing-box initial_path) and updates
// them in the background, so connecting never waits for a download (that wait was up to
// 2 × 15 s on every connect while the downloads kept failing).
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hiddify/features/muse/data/bundled_compat_rule_sets.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:path/path.dart' as p;

/// Built-in lists (国内直连 + 恶意 / 钓鱼 / 挖矿).
const museCoreRuleSets = [
  'geosite-cn',
  'geoip-cn',
  'geosite-malware',
  'geosite-phishing',
  'geosite-cryptominers',
  'geoip-malware',
  'geoip-phishing',
];

/// 1.44.0：不再用的旧列表（去广告），安装时从本机删掉，不留在磁盘上。
const museObsoleteRuleSets = ['geosite-category-ads-all'];

/// 1.4.1: plus the geosite lists the 分流 presets use (logic/rules_tools.dart).
List<String> get museBundledRuleSets => [...museCoreRuleSets, for (final g in musePresetGeosites) 'geosite-$g'];

/// Copies the bundled rule-sets into [baseDir]/rule-sets (only files that are missing or differ
/// in size, so an app update brings newer lists). Never throws.
Future<int> museInstallBundledRuleSets(String baseDir, {AssetBundle? bundle}) async {
  final b = bundle ?? rootBundle;
  var copied = 0;
  try {
    final dir = Directory(p.join(baseDir, 'rule-sets'));
    await dir.create(recursive: true);
    for (final name in museObsoleteRuleSets) {
      try {
        final f = File(p.join(dir.path, '$name.srs'));
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    for (final name in museBundledRuleSets) {
      try {
        final data = await b.load('assets/rule-sets/$name.srs');
        final file = File(p.join(dir.path, '$name.srs'));
        if (file.existsSync() && file.lengthSync() == data.lengthInBytes) continue;
        await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
        copied++;
      } catch (_) {
        // a missing asset just means that list is downloaded as before
      }
    }
  } catch (_) {}
  return copied;
}

/// 1.11.0 冷启动: the preference holding the app build whose bundled lists are already installed.
const museRuleSetsStampKey = 'muse_rule_sets_installed';

/// 1.11.0: true when the lists of this [stamp] (app version + build) are in place, so start-up can
/// skip reading ~1.6 MB of assets just to compare sizes (it used to read every list on every start).
bool museBundledRuleSetsCurrent({required String? saved, required String stamp, required String baseDir, String? workingDir}) {
  if (saved != stamp || stamp.isEmpty) return false;
  try {
    final dir = p.join(baseDir, 'rule-sets');
    return museBundledRuleSets.every((n) => File(p.join(dir, '$n.srs')).existsSync()) &&
        (workingDir == null || museCompatBundledRuleSets.every((n) => File(museCompatRuleSetPath(workingDir, n)).existsSync()));
  } catch (_) {
    return false;
  }
}
