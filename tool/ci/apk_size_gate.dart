// 穿云 1.35.2 #10 - APK 体积守门：每个架构的 APK 不得超过上一版正式发布里同名包的 +5%。
// 上一版 = GitHub 上最新一个已发布（非草稿、非预发布）、且 tag 不是本次 tag 的 release；读它的资源大小。
// 读不到（无网络、无令牌、没有上一版、上一版没有这个包）就跳过该架构并给出警告，不拦构建。
// usage: dart run tool/ci/apk_size_gate.dart <out 目录>
//        环境变量：GITHUB_REPOSITORY、GITHUB_TOKEN（可选）、GITHUB_REF_NAME（本次 tag / 分支，用于排除自己）
import 'dart:convert';
import 'dart:io';

/// 各架构的发布包名。
const museApkNames = ['Chuanyun-Android-arm64.apk', 'Chuanyun-Android-armeabi-v7a.apk', 'Chuanyun-Android-x86_64.apk'];

/// 允许比上一版大多少（5%）。
const museApkGrowthLimit = 0.05;

/// 从 releases 列表（GitHub API 原样）里挑出上一版：已发布、非预发布、tag 不等于 [currentRef]，取最新发布的一个。
Map<String, dynamic>? musePreviousRelease(List<dynamic> releases, {String? currentRef}) {
  final cands = releases
      .whereType<Map<String, dynamic>>()
      .where((r) => r['draft'] != true && r['prerelease'] != true && r['published_at'] != null)
      .where((r) => currentRef == null || r['tag_name'] != currentRef)
      .toList()
    ..sort((a, b) => '${b['published_at']}'.compareTo('${a['published_at']}'));
  return cands.isEmpty ? null : cands.first;
}

/// 上一版里各包的大小（字节）。
Map<String, int> museReleaseAssetSizes(Map<String, dynamic> release) => {
      for (final a in (release['assets'] as List? ?? const []).whereType<Map<String, dynamic>>())
        if (a['name'] is String && a['size'] is int) a['name'] as String: a['size'] as int,
    };

enum MuseSizeVerdict { ok, tooBig, skipped }

class MuseSizeCheck {
  const MuseSizeCheck(this.name, this.verdict, {this.size, this.previous, this.limit});
  final String name;
  final MuseSizeVerdict verdict;
  final int? size;
  final int? previous;
  final int? limit;

  String get line => switch (verdict) {
        MuseSizeVerdict.ok => '$name ${_mb(size!)} ≤ 上一版 ${_mb(previous!)} +5%（${_mb(limit!)}）',
        MuseSizeVerdict.tooBig => '$name ${_mb(size!)} 超过上一版 ${_mb(previous!)} +5%（上限 ${_mb(limit!)}）',
        MuseSizeVerdict.skipped => '$name 没有上一版大小可比，跳过',
      };
}

String _mb(int b) => '${(b / 1048576).toStringAsFixed(2)} MB';

/// 逐包比较：[sizes] 是本次构建出的包，[previous] 是上一版的包大小（为 null 表示读不到）。
List<MuseSizeCheck> museCheckApkSizes(Map<String, int> sizes, Map<String, int>? previous) => [
      for (final name in museApkNames)
        if (sizes[name] case final size?)
          if (previous?[name] case final prev? when prev > 0)
            MuseSizeCheck(
              name,
              size <= (prev * (1 + museApkGrowthLimit)).floor() ? MuseSizeVerdict.ok : MuseSizeVerdict.tooBig,
              size: size,
              previous: prev,
              limit: (prev * (1 + museApkGrowthLimit)).floor(),
            )
          else
            MuseSizeCheck(name, MuseSizeVerdict.skipped, size: size),
    ];

Future<List<dynamic>?> _releases(String repo, String? token) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$repo/releases?per_page=30'));
    req.headers.set('Accept', 'application/vnd.github+json');
    if (token != null && token.isNotEmpty) req.headers.set('Authorization', 'Bearer $token');
    final res = await req.close().timeout(const Duration(seconds: 30));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      stdout.writeln('::warning title=APK 体积守门::读上一版 release 失败（HTTP ${res.statusCode}），跳过');
      return null;
    }
    return jsonDecode(body) as List<dynamic>;
  } catch (e) {
    stdout.writeln('::warning title=APK 体积守门::读上一版 release 失败（$e），跳过');
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<void> main(List<String> args) async {
  final outDir = args.isEmpty ? 'out' : args.first;
  final env = Platform.environment;
  final sizes = <String, int>{
    for (final n in museApkNames)
      if (File('$outDir/$n').existsSync()) n: File('$outDir/$n').lengthSync(),
  };
  if (sizes.isEmpty) {
    stdout.writeln('::warning title=APK 体积守门::$outDir 里没有 APK，跳过');
    return;
  }
  Map<String, int>? previous;
  String? prevTag;
  final repo = env['GITHUB_REPOSITORY'];
  if (repo == null || repo.isEmpty) {
    stdout.writeln('::warning title=APK 体积守门::没有 GITHUB_REPOSITORY，跳过');
  } else {
    final list = await _releases(repo, env['GITHUB_TOKEN']);
    final prev = list == null ? null : musePreviousRelease(list, currentRef: env['GITHUB_REF_NAME']);
    if (list != null && prev == null) stdout.writeln('::warning title=APK 体积守门::没有已发布的上一版，跳过');
    if (prev != null) {
      prevTag = '${prev['tag_name']}';
      previous = museReleaseAssetSizes(prev);
    }
  }
  final checks = museCheckApkSizes(sizes, previous);
  final summary = env['GITHUB_STEP_SUMMARY'];
  var bad = false;
  for (final c in checks) {
    final text = prevTag == null ? c.line : '${c.line}（上一版 $prevTag）';
    switch (c.verdict) {
      case MuseSizeVerdict.ok:
        stdout.writeln('::notice title=APK 体积守门::$text');
      case MuseSizeVerdict.skipped:
        stdout.writeln('::warning title=APK 体积守门::$text');
      case MuseSizeVerdict.tooBig:
        stdout.writeln('::error title=APK 体积守门::$text');
        bad = true;
    }
    if (summary != null && summary.isNotEmpty) File(summary).writeAsStringSync('APK 体积：$text\n', mode: FileMode.append);
  }
  if (bad) exit(1);
}
