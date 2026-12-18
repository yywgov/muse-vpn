// 穿云 1.35.2 #1 - 规则集可更新（纯逻辑，单测）。
// 「更新规则」只在用户点按或启动时（每天最多一次）检查；没有计时器、不轮询。每个内置规则集单独下载、单独校验
// （SRS 文件头 + zlib 能完整解开 + 大小在合理范围），过了才原子替换本机副本；下载失败或校验失败就把该规则集恢复成
// 随应用提供的内置版。
// 让内核用上新文件而不改 sing-box：内核里远程规则集的缓存记着下载地址的哈希，地址一变就不用旧缓存、改从
// initial_path（也就是我们刚写好的本机副本）加载——所以已更新的规则集在交给内核的地址后面加 `?v=<日期>`
// （下载地址本身不变，查询参数被服务器忽略；规则集的 tag 只取文件名，不受影响）。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

/// hiddify-geo 的规则集（去广告 / 恶意 / 钓鱼 / 挖矿、按地区直连）。
const museHiddifyGeoBase = 'https://raw.githubusercontent.com/hiddify/hiddify-geo/rule-set';

/// sing-geosite（分流预设用的 geosite 列表）。
const museSingGeositeBase = 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/';

const _blockLists = {
  'geosite-category-ads-all',
  'geosite-malware',
  'geosite-phishing',
  'geosite-cryptominers',
  'geoip-malware',
  'geoip-phishing',
};

/// 内置规则集 [name]（不含 .srs）的下载地址——与内核按分流规则下载的地址同源。
String museRuleSetSourceUrl(String name) {
  if (_blockLists.contains(name)) return '$museHiddifyGeoBase/block/$name.srs';
  if (name == 'geosite-cn' || name == 'geoip-cn') return '$museHiddifyGeoBase/country/$name.srs';
  return '$museSingGeositeBase$name.srs';
}

/// 规则集文件大小上限（最大的内置列表约 0.6 MB）。
const museRuleSetMaxBytes = 16 * 1024 * 1024;

/// 新文件不能比内置版小太多（防止拿到被截断 / 被替换的内容）。
const museRuleSetMinShare = 0.2;

/// 校验一个下载回来的 .srs：sing-box 二进制规则集 = 'SRS' + 版本字节（1–8）+ zlib 数据，且能完整解开。
/// 返回 null 表示通过，否则是中文原因。[bundledSize] 是内置版大小（没有就不比）。
String? museValidateRuleSet(Uint8List bytes, {int? bundledSize}) {
  if (bytes.length < 8) return '文件太小';
  if (bytes.length > museRuleSetMaxBytes) return '文件太大';
  if (bytes[0] != 0x53 || bytes[1] != 0x52 || bytes[2] != 0x53) return '不是规则集文件';
  if (bytes[3] < 1 || bytes[3] > 8) return '规则集版本不认识';
  if (bytes[4] != 0x78) return '规则集内容损坏';
  try {
    final out = ZLibDecoder().convert(bytes.sublist(4));
    if (out.isEmpty) return '规则集内容为空';
    // zlib 流以解压后内容的 Adler-32 结尾（文件也到此为止）：对不上 = 被截断或被改过
    final n = bytes.length;
    final tail = (bytes[n - 4] << 24) | (bytes[n - 3] << 16) | (bytes[n - 2] << 8) | bytes[n - 1];
    if (museAdler32(out) != tail) return '规则集内容不完整';
  } catch (_) {
    return '规则集内容损坏';
  }
  if (bundledSize != null && bundledSize > 1024 && bytes.length < bundledSize * museRuleSetMinShare) return '比内置版小太多，可能不完整';
  return null;
}

/// zlib 用的 Adler-32 校验和。
int museAdler32(List<int> data) {
  var a = 1, b = 0;
  for (final x in data) {
    a = (a + x) % 65521;
    b = (b + a) % 65521;
  }
  return (b << 16) | a;
}

/// 启动时的自动检查：从没查过或上次不是今天（本地日期）才查——每天最多一次。
bool museRuleSetCheckDue(String? lastCheck, DateTime now) {
  if (lastCheck == null || lastCheck.isEmpty) return true;
  final last = DateTime.tryParse(lastCheck);
  if (last == null) return true;
  final l = last.toLocal();
  return l.year != now.year || l.month != now.month || l.day != now.day;
}

/// 本机已更新过的规则集：名字 → (版本日期 v, 服务器 ETag)。
class MuseRuleSetUpdates {
  const MuseRuleSetUpdates(this.entries);

  final Map<String, ({String v, String etag})> entries;

  static const empty = MuseRuleSetUpdates({});

  static MuseRuleSetUpdates parse(String raw) {
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return MuseRuleSetUpdates({
        for (final e in m.entries)
          if (e.value is Map) e.key: (v: '${(e.value as Map)['v'] ?? ''}', etag: '${(e.value as Map)['etag'] ?? ''}'),
      });
    } catch (_) {
      return empty;
    }
  }

  String encode() => jsonEncode({for (final e in entries.entries) e.key: {'v': e.value.v, 'etag': e.value.etag}});

  String? versionOf(String name) {
    final v = entries[name]?.v;
    return v == null || v.isEmpty ? null : v;
  }

  MuseRuleSetUpdates withUpdated(String name, String v, String etag) => MuseRuleSetUpdates({...entries, name: (v: v, etag: etag)});

  /// 退回内置版：去掉这一项（交给内核的地址恢复原样）。
  MuseRuleSetUpdates without(String name) => MuseRuleSetUpdates({...entries}..remove(name));
}

/// 版本日期：20261218。
String museRuleSetStamp(DateTime now) =>
    '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

String _baseName(String url) {
  final path = url.split('#').first.split('?').first;
  final file = path.split('/').last;
  return file.endsWith('.srs') ? file.substring(0, file.length - 4) : file;
}

/// 去掉 [museVersionedRuleSetUrl] 加的 `?v=`（只认我们自己加的这一种）。
String museStripRuleSetVersion(String url) => url.replaceFirst(RegExp(r'\?v=\d{8}$'), '');

/// 交给内核的地址：这个规则集在本机更新过就加 `?v=<日期>`。[region] 用来把 `{region}` 换成实际地区再查名字
/// （地址里的 `{region}` 照旧留给内核替换）。
String museVersionedRuleSetUrl(String url, MuseRuleSetUpdates updates, {String? region}) {
  final clean = museStripRuleSetVersion(url);
  if (clean.contains('?')) return clean; // 带查询参数的远程地址是用户自己的，不动
  var name = _baseName(clean);
  if (name.contains('{region}')) {
    if (region == null || region.isEmpty || region == 'other') return clean;
    name = name.replaceAll('{region}', region);
  }
  final v = updates.versionOf(name);
  return v == null ? clean : '$clean?v=$v';
}

/// 整份规则：每条规则里指向已更新规则集的地址加上版本（其余不动；没有更新时原样返回同一个列表）。
List<Rule> museApplyRuleSetVersions(List<Rule> rules, MuseRuleSetUpdates updates, {String? region}) {
  if (updates.entries.isEmpty) return rules;
  return [
    for (final r in rules)
      if (r.ruleSets.isEmpty)
        r
      else
        r.deepCopy()
          ..ruleSets.clear()
          ..ruleSets.addAll([for (final u in r.ruleSets) museVersionedRuleSetUrl(u, updates, region: region)]),
  ];
}

/// 一次更新的结果。
class MuseRuleSetUpdateResult {
  const MuseRuleSetUpdateResult({this.updated = const [], this.unchanged = const [], this.reverted = const {}});

  /// 换成新版的
  final List<String> updated;

  /// 服务器说没变（304）或内容相同
  final List<String> unchanged;

  /// 下载 / 校验失败、已用内置版的：名字 → 原因
  final Map<String, String> reverted;

  /// 给用户的一句话。
  String get summary {
    final parts = <String>[
      if (updated.isNotEmpty) '已更新 ${updated.length} 个',
      if (unchanged.isNotEmpty) '${unchanged.length} 个已是最新',
      if (reverted.isNotEmpty) '${reverted.length} 个更新失败，已用内置版',
    ];
    return parts.isEmpty ? '没有需要更新的规则' : parts.join('，');
  }
}
