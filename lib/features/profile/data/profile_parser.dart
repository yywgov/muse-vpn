import 'package:hiddify/features/muse/logic/sub_headers.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/sub_tools.dart';
import 'package:hiddify/features/muse/logic/import_file.dart';
import 'package:hiddify/features/muse/logic/import_rescue.dart';
import 'dart:convert';
import 'dart:io';

import 'package:dartx/dartx.dart';
import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/core/http_client/dio_http_client.dart';
import 'package:hiddify/features/profile/data/profile_data_mapper.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_failure.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_proxy_type.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:meta/meta.dart';

/// parse profile subscription url and headers for data
///
/// ***name parser hierarchy:***
/// - UserOverride.name
/// - `profile-title` header
/// - `content-disposition` header
/// - url fragment (remote only, example: `https://example.com/config#user`) -> name=`user`
/// - url filename extension (remote only, example: `https://example.com/config.json`) -> name=`config`
/// - if none of these methods return a non-blank string, switch(profileType)
/// - remote:  fallback to `Remote Profile`
/// - local: fallback to protocol, extracted from content by protocol()
///
/// Note: the url-based steps (fragment, filename) apply to remote profiles only,
/// since local profiles have no url. Every step treats a whitespace-only result
/// as blank, so it falls through to the next step.

class ProfileParser {
  // Synthetic sentinel assigned to `total` for "unlimited" traffic (subscription-userinfo total=0 or
  // missing). It MUST stay above the 10 TB "unlimited" threshold the UI uses to decide whether to show
  // "∞" (isInfinitSize() in lib/utils/number_formatters.dart, and profile_tile.dart). The previous
  // value (~857 GiB) was below that gate, so total=0 rendered as a finite cap / "quota exceeded".
  // See https://github.com/hiddify/hiddify-app/issues/1974 . 1000 TiB.
  static const infiniteTrafficThreshold = 1_099_511_627_776_000;
  static const infiniteTimeThreshold = 92_233_720_368;
  /// 穿云 1.1.1: a subscription may name itself and report its traffic and update interval,
  /// nothing more. It can no longer replace the direct DNS (udp://223.5.5.5), the node test
  /// URL, turn on TLS fragmentation or chain the tunnel through WARP / Psiphon.
  static const allowedProfileHeaders = [
    'profile-title',
    'content-disposition',
    'subscription-userinfo',
    'profile-update-interval',
    'support-url',
    'profile-web-page-url',
  ];

  final Ref _ref;
  final DioHttpClient _httpClient;

  ProfileParser({required Ref ref, required DioHttpClient httpClient}) : _ref = ref, _httpClient = httpClient;
  TaskEither<ProfileFailure, ProfileEntriesCompanion> addLocal({
    required String id,
    required String content,
    required String tempFilePath,
    required UserOverride? userOverride,
  }) {
    return TaskEither.tryCatch(() async {
          await expandRemoteLinesInParallel(
            tempFilePath: tempFilePath,
            httpClient: _httpClient,
            cancelToken: CancelToken(),
            ref: _ref,
          );
          // 穿云 1.35.1 需求 13：粘贴 / 文件内容先整理（链接、Base64、通用订阅格式、JSON 配置；坏节点跳过）
          await museRescueTempFile(tempFilePath);
        }, (_, _) => const ProfileFailure.unexpected())
        .flatMap((_) => TaskEither.fromEither(populateHeaders(content: content)))
        .flatMap(
          (populatedHeaders) => TaskEither.fromEither(
            parse(
              tempFilePath: tempFilePath,
              profile: ProfileEntity.local(
                id: id,
                active: true,
                name: '',
                lastUpdate: DateTime.now(),
                userOverride: userOverride,
                populatedHeaders: populatedHeaders,
              ),
            ).flatMap((profEntity) => Either.tryCatch(() => profEntity.toInsertEntry(), ProfileFailure.unexpected)),
          ),
        );
  }

  TaskEither<ProfileFailure, ProfileEntriesCompanion> addRemote({
    required String id,
    required String url,
    required String tempFilePath,
    required UserOverride? userOverride,
    CancelToken? cancelToken,
  }) => _downloadProfile(url, tempFilePath, cancelToken, profileId: id).flatMap(
    (remoteHeaders) =>
        TaskEither.fromEither(
          populateHeaders(content: File(tempFilePath).readAsStringSync(), remoteHeaders: remoteHeaders),
        ).flatMap(
          (populatedHeaders) => TaskEither.fromEither(
            parse(
              tempFilePath: tempFilePath,
              profile: ProfileEntity.remote(
                id: id,
                active: true,
                name: '',
                url: url,
                lastUpdate: DateTime.now(),
                userOverride: userOverride,
                populatedHeaders: populatedHeaders,
              ),
            ).flatMap((profEntity) => Either.tryCatch(() => profEntity.toInsertEntry(), ProfileFailure.unexpected)),
          ),
        ),
  );

  TaskEither<ProfileFailure, ProfileEntriesCompanion> updateRemote({
    required RemoteProfileEntity rp,
    required String tempFilePath,
    CancelToken? cancelToken,
  }) => _downloadProfile(rp.url, tempFilePath, cancelToken, profileId: rp.id).flatMap(
    (remoteHeaders) =>
        TaskEither.fromEither(
          populateHeaders(content: File(tempFilePath).readAsStringSync(), remoteHeaders: remoteHeaders),
        ).flatMap(
          (populatedHeaders) => TaskEither.fromEither(
            parse(
              tempFilePath: tempFilePath,
              profile: rp.copyWith(populatedHeaders: populatedHeaders),
            ).flatMap((profEntity) => Either.tryCatch(() => profEntity.toUpdateEntry(), ProfileFailure.unexpected)),
          ),
        ),
  );

  Either<ProfileFailure, ProfileEntriesCompanion> offlineUpdate({
    required ProfileEntity profile,
    required String tempFilePath,
  }) => profile
      .map(
        remote: (rp) => parse(profile: rp, tempFilePath: tempFilePath),
        local: (lp) => parse(tempFilePath: tempFilePath, profile: lp),
      )
      .flatMap((profEntity) => Either.tryCatch(() => profEntity.toUpdateEntry(), ProfileFailure.unexpected));

  TaskEither<ProfileFailure, Map<String, dynamic>> _downloadProfile(
    String url,
    String tempFilePath,
    CancelToken? cancelToken, {
    String? profileId,
  }) => TaskEither.tryCatch(() async {
    // if (url.startsWith("http://"))
    //   throw const ProfileFailure.invalidUrl('HTTP is not supported. Please use HTTPS for secure connection.');

    // 穿云 1.35.1 需求 13：服务器按 UA 给格式。先用设置里的 UA；拿到的内容里没有能用的节点、或服务器拒绝（4xx / 5xx）时，
    // 换其他 UA 再要一次（网络不通、超时不换，免得白等）。都不行时用第一次拿到的内容交给内核。
    final order = museImportUserAgentOrder(_ref.read(MusePrefs.subUserAgent));
    Response<dynamic>? firstRs;
    Response<dynamic>? goodRs;
    _FetchFailure? firstFailure;
    String? firstBody;
    for (final key in order) {
      final Response<dynamic> rs;
      try {
        rs = await _download(url, tempFilePath, cancelToken, profileId: profileId, uaKey: key);
      } on _FetchFailure catch (e) {
        if (!e.retryable) {
          if (firstRs == null) throw e.failure;
          break;
        }
        firstFailure ??= e;
        continue;
      }
      await expandRemoteLinesInParallel(
        tempFilePath: tempFilePath,
        httpClient: _httpClient,
        cancelToken: cancelToken ?? CancelToken(),
        ref: _ref,
      );
      final body = utf8.decode(await File(tempFilePath).readAsBytes(), allowMalformed: true);
      if ((await museRescueTempFile(tempFilePath)).ok) {
        goodRs = rs;
        break;
      }
      firstRs ??= rs;
      firstBody ??= body;
    }
    final rs = goodRs ?? firstRs;
    if (rs == null) throw firstFailure!.failure;
    if (goodRs == null) {
      // 换了 UA 也没拿到能用的内容：放回第一次的内容，交给内核判断（它给不出节点时报整理时的中文原因）
      await File(tempFilePath).writeAsString(firstBody!);
      await museRescueTempFile(tempFilePath);
    }
    // fixing headers before return
    return rs.headers.map.map((key, value) {
      if (value.length == 1) return MapEntry(key, value.first);
      return MapEntry(key, value);
    });
  }, (err, st) => err is ProfileFailure ? err : ProfileFailure.unexpected(err, st));

  /// One download of the subscription with the user agent of [uaKey] (设置 › 节点 › 订阅 UA keys).
  Future<Response<dynamic>> _download(String url, String tempFilePath, CancelToken? cancelToken, {String? profileId, required String uaKey}) => _httpClient
      .download(
        url.trim(),
        tempFilePath,
        cancelToken: cancelToken,
        // 穿云 1.5.0 #41: 设置 › 节点 › 订阅更新方式
        // 穿云 1.14.0 R14: 订阅自定义请求头 (never logged)
        extraHeaders: museSubHeadersFor(_ref.read(MusePrefs.subHeaders), profileId),
        pickMode: (proxyUp) => museSubFetchMode(MuseSubFetch.fromKey(_ref.read(MusePrefs.subFetch)), proxyUp: proxyUp),
        // 穿云 1.4.1: 设置 › 节点 › 订阅 UA ('auto' keeps the app's own)
        userAgent:
            museUserAgentFor(uaKey, appVersion: '') ??
            (_ref.read(ConfigOptions.useXrayCoreWhenPossible)
                ? _httpClient.userAgent.replaceAll("HiddifyNext", "HiddifyNextX")
                : null),
      )
      .catchError((Object err) {
        if (err is! DioException) throw err;
        if (CancelToken.isCancel(err)) {
          throw const ProfileFailure.cancelByUser('HTTP request for getting profile content canceled by user.');
        }
        // 穿云 1.5.0 #45: the status code / cause in plain words with what to try
        final plain = museSubFetchError(
          status: err.response?.statusCode,
          kind: err.type.name,
          detail: '${err.error ?? err.message ?? ''}',
        );
        // 1.35.1：服务器回了错误码（换个 UA 可能就给）→ 可重试；网络不通、超时 → 不重试
        throw _FetchFailure(
          plain.isNotEmpty ? ProfileFailure.unexpected(plain, err.stackTrace) : ProfileFailure.unexpected(err, err.stackTrace),
          retryable: err.response != null,
        );
      });

  Future<void> expandRemoteLinesInParallel({
    required String tempFilePath,
    required DioHttpClient httpClient,
    required CancelToken cancelToken,
    required Ref ref,
    int parallelism = 4,
  }) async {
    final content = await File(tempFilePath).readAsString();
    final lines = content.split('\n');

    final results = List<String?>.filled(lines.length, null);

    int index = 0;

    Future<void> worker() async {
      while (true) {
        if (cancelToken.isCancelled) return;

        final currentIndex = index++;
        if (currentIndex >= lines.length) return;

        final line = lines[currentIndex];

        // Non-URL
        if (!line.startsWith('http://') && !line.startsWith('https://')) {
          results[currentIndex] = line.trim();
          continue;
        }

        try {
          final tmpPath = '$tempFilePath.$currentIndex';

          await httpClient.download(
            line,
            tmpPath,
            cancelToken: cancelToken,
            userAgent:
                museUserAgentFor(ref.read(MusePrefs.subUserAgent), appVersion: '') ??
                (ref.read(ConfigOptions.useXrayCoreWhenPossible)
                    ? httpClient.userAgent.replaceAll('HiddifyNext', 'HiddifyNextX')
                    : null),
          );

          results[currentIndex] = (await File(tmpPath).readAsString()).trim();
        } catch (err) {
          if (err is DioException && CancelToken.isCancel(err)) {
            return;
          }
          results[currentIndex] = '';
        }
      }
    }

    // Start workers
    await Future.wait(List.generate(parallelism, (_) => worker()));

    if (results.any((e) => e != null)) {
      final newContent = results.join("\n");
      await File(tempFilePath).writeAsString(newContent);
    }
  }

  static Either<ProfileFailure, Map<String, dynamic>> populateHeaders({
    required String content,
    Map<String, dynamic>? remoteHeaders,
  }) => Either.tryCatch(() {
    final contentHeaders = _parseHeadersFromContent(content);
    final merged = _mergeAndValidateHeaders(contentHeaders, remoteHeaders ?? {});
    // 穿云 1.5.0: no header — the 「剩余流量 / 到期」 entries or a STATUS= line may say it instead
    if (!merged.containsKey('subscription-userinfo')) {
      final fromNames = museSubInfoFromContent(content);
      if (fromNames != null) merged['subscription-userinfo'] = fromNames;
    }
    return merged;
  }, ProfileFailure.unexpected);

  static Map<String, dynamic> _mergeAndValidateHeaders(
    Map<String, dynamic> contentHeaders,
    Map<String, dynamic> remoteHeaders,
  ) {
    for (final entry in contentHeaders.entries) {
      if (!remoteHeaders.keys.contains(entry.key)) {
        remoteHeaders[entry.key] = entry.value;
      }
    }
    final headers = <String, dynamic>{};
    for (final entry in remoteHeaders.entries) {
      if (allowedProfileHeaders.contains(entry.key) && entry.value != null && entry.value.toString().isNotEmpty) {
        headers[entry.key] = entry.value;
      }
    }
    return headers;
  }

  static Map<String, dynamic> _parseHeadersFromContent(String content) {
    final headers = <String, dynamic>{};
    final content_ = safeDecodeBase64(content);
    final lines = content_.split("\n");
    final linesToProcess = lines.length < 10 ? lines.length : 10;
    for (int i = 0; i < linesToProcess; i++) {
      final line = lines[i];
      if (line.startsWith("#") || line.startsWith("//")) {
        final index = line.indexOf(':');
        if (index == -1) continue;
        final key = line.substring(0, index).replaceFirst(RegExp("^#|//"), "").trim().toLowerCase();
        final value = line.substring(index + 1).trim();
        headers[key] = value;
      }
    }
    return headers;
  }

  /// Parse a `subscription-userinfo` header, e.g.
  /// `upload=0; download=1024; total=10240; expire=1704054600`.
  ///
  /// Tolerant of real-world noise: a segment without a `key=value` pair (a
  /// stray `;;`, a trailing `;`, or a malformed token) is skipped instead of
  /// throwing and failing the whole profile parse. Values may be decimals and
  /// are truncated to int. `upload` and `download` are required; a missing or
  /// `0` `total`/`expire` is treated as "unlimited".
  @visibleForTesting
  static SubscriptionInfo? parseSubscriptionInfo(String subInfoStr) => _parseSubscriptionInfo(subInfoStr);

  static SubscriptionInfo? _parseSubscriptionInfo(String subInfoStr) {
    final map = <String, int?>{};
    for (final segment in subInfoStr.split(';')) {
      final parts = segment.split('=');
      if (parts.length < 2) continue;
      final key = parts.first.trim();
      if (key.isEmpty) continue;
      map[key] = num.tryParse(parts[1].trim())?.toInt();
    }
    // 穿云 1.5.0: some panels leave out upload (or send it empty)
    map["upload"] ??= 0;
    map.putIfAbsent("total", () => null);
    map.putIfAbsent("expire", () => null);
    if (map case {"upload": final upload?, "download": final download?, "total": final total, "expire": var expire}) {
      final total1 = (total == null || total == 0) ? infiniteTrafficThreshold + 1 : total;
      expire = (expire == null || expire == 0) ? infiniteTimeThreshold : expire;
      return SubscriptionInfo(
        upload: upload,
        download: download,
        total: total1,
        expire: DateTime.fromMillisecondsSinceEpoch(expire * 1000),
      );
    }
    return null;
  }

  /// Extract a filename from a `content-disposition` header.
  ///
  /// Prefers the RFC 5987 extended form `filename*=UTF-8''<percent-encoded>`,
  /// which is how servers send non-ASCII names (Persian, Chinese, emoji …),
  /// and falls back to the plain quoted form `filename="name.txt"`. Returns ''
  /// when neither is present or the extended value can't be decoded.
  @visibleForTesting
  static String filenameFromContentDisposition(String header) {
    // filename*=charset'lang'<percent-encoded-value>; charset'lang' is optional here to
    // also accept servers that omit it (filename*=%D9%BE...).
    if (RegExp(r"filename\*\s*=\s*(?:[^']*'[^']*')?([^;]+)", caseSensitive: false).firstMatch(header) case final m?) {
      final raw = m.group(1)?.trim() ?? '';
      if (raw.isNotEmpty) {
        try {
          return Uri.decodeComponent(raw);
        } catch (_) {
          // Malformed percent-encoding → fall back to the quoted form below.
        }
      }
    }
    if (RegExp('filename="([^"]*)"').firstMatch(header) case final m?) {
      return m.group(1) ?? '';
    }
    return '';
  }

  @visibleForTesting
  static Either<ProfileFailure, ProfileEntity> parse({required String tempFilePath, required ProfileEntity profile}) =>
      Either.tryCatch(() {
        final headers = Map<String, dynamic>.from(profile.populatedHeaders ?? {});
        var name = '';
        if (profile.userOverride?.name case final String oName when oName.isNotBlank) {
          name = oName;
        }

        if (headers['profile-title'] case final String titleHeader when name.isBlank) {
          if (titleHeader.startsWith("base64:")) {
            name = utf8.decode(base64.decode(titleHeader.replaceFirst("base64:", "")));
          } else {
            name = titleHeader.trim();
          }
        }
        if (headers['content-disposition'] case final String contentDispositionHeader when name.isBlank) {
          name = filenameFromContentDisposition(contentDispositionHeader);
        }
        if (profile case RemoteProfileEntity(:final url)) {
          if (Uri.parse(url).fragment case final fragment when name.isBlank) {
            name = fragment;
          }
          if (url.split("/").lastOrNull case final part? when name.isBlank) {
            final pattern = RegExp(r"\.(json|yaml|yml|txt)[\s\S]*");
            name = part.replaceFirst(pattern, "");
          }
        }
        if (name.isBlank) {
          switch (profile) {
            case RemoteProfileEntity():
              name = "Remote Profile";

            case LocalProfileEntity():
              name = protocol(File(tempFilePath).readAsStringSync());
          }
        }

        final isAutoUpdateDisable = profile.userOverride?.isAutoUpdateDisable ?? false;
        ProfileOptions? options;
        if (profile.userOverride?.updateInterval case final int updateInterval
            when updateInterval > 0 && !isAutoUpdateDisable) {
          options = ProfileOptions(updateInterval: Duration(hours: updateInterval));
        }
        if (headers['profile-update-interval'] case final String updateIntervalStr
            when options == null && !isAutoUpdateDisable) {
          // Convention: a positive integer number of hours. Ignore anything else
          // (a decimal, garbage, or <= 0) instead of failing the whole parse.
          if (int.tryParse(updateIntervalStr.trim()) case final hours? when hours > 0) {
            options = ProfileOptions(updateInterval: Duration(hours: hours));
          }
        }

        SubscriptionInfo? subInfo;
        if (headers['subscription-userinfo'] case final String subInfoStr) {
          subInfo = _parseSubscriptionInfo(subInfoStr);
        }

        // Standalone headers: valid with or without `subscription-userinfo`.
        String? webPageUrl;
        if (headers['profile-web-page-url'] case final String profileWebPageUrl when isUrl(profileWebPageUrl)) {
          webPageUrl = profileWebPageUrl;
        }
        String? supportUrl;
        if (headers['support-url'] case final String profileSupportUrl when isUrl(profileSupportUrl)) {
          supportUrl = profileSupportUrl;
        }

        return profile.map(
          remote: (rp) => rp.copyWith(
            name: name,
            lastUpdate: DateTime.now(),
            options: options,
            subInfo: subInfo,
            webPageUrl: webPageUrl,
            supportUrl: supportUrl,
          ),
          local: (lp) => lp.copyWith(name: name, lastUpdate: DateTime.now()),
        );
      }, ProfileFailure.unexpected);

  static String protocol(String content) {
    if (content.contains("[Interface]")) {
      return ProxyType.wireguard.label;
    }
    final lines = content.split('\n');
    String? name;
    for (final line in lines) {
      final uri = Uri.tryParse(line);
      if (uri == null) continue;
      final fragment = uri.hasFragment ? Uri.decodeComponent(uri.fragment.split(" -> ")[0]) : null;
      name ??= switch (uri.scheme) {
        'ss' => fragment ?? ProxyType.shadowsocks.label,
        'ssconf' => fragment ?? ProxyType.shadowsocks.label,
        'vmess' => ProxyType.vmess.label,
        'vless' => fragment ?? ProxyType.vless.label,
        'trojan' => fragment ?? ProxyType.trojan.label,
        'tuic' => fragment ?? ProxyType.tuic.label,
        'hy2' || 'hysteria2' => fragment ?? ProxyType.hysteria2.label,
        'hy' || 'hysteria' => fragment ?? ProxyType.hysteria.label,
        'ssh' => fragment ?? ProxyType.ssh.label,
        'wg' => fragment ?? ProxyType.wireguard.label,
        'awg' => fragment ?? ProxyType.awg.label,
        'shadowtls' => fragment ?? ProxyType.shadowtls.label,
        'mieru' => fragment ?? ProxyType.mieru.label,
        'warp' => fragment ?? ProxyType.warp.label,
        // any other link (psiphon://, anytls://, naive+https://, ...): its name, else its scheme
        final scheme when scheme.isNotEmpty && line.trimLeft().startsWith('$scheme://') =>
          fragment ?? _schemeLabel(scheme),
        _ => null,
      };
    }
    return name ?? ProxyType.unknown.label;
  }

  /// Display label for a link scheme: the matching [ProxyType] label (naive+https -> Naive),
  /// otherwise the capitalized scheme (psiphon -> Psiphon).
  static String _schemeLabel(String scheme) {
    final base = scheme.split('+').first;
    final type = ProxyType.fromJson(base);
    if (type != ProxyType.unknown) return type.label;
    return base[0].toUpperCase() + base.substring(1);
  }

  static String profileOverrideHelper({required ProfileEntriesCompanion profile}) => '{}';

  /// The per-profile override of the app's config options. Always empty since 穿云 1.1.1:
  /// stored headers of older subscriptions (`extra-security`, `fragment`, DNS / test-url
  /// overrides) are ignored on every connect, so an already-imported profile is cut too.
  static String profileOverride({
    required Map<String, dynamic>? populatedHeaders,
    required UserOverride? userOverride,
  }) => '{}';

  static Map<String, dynamic> applyProfileOverride(Map<String, dynamic> main, String? profileOverride) {
    if (profileOverride == null) return main;
    if (profileOverride.contains("{")) {
      final profileOverrideMap = jsonDecode(profileOverride) as Map<String, dynamic>;
      return _mergeJson(main, profileOverrideMap);
    } else {
      return main;
    }
  }

  static Map<String, dynamic> _mergeJson(Map<String, dynamic> main, Map<String, dynamic> override) {
    override.forEach((key, value) {
      if (main.containsKey(key)) {
        if (main[key] is Map<String, dynamic> && value is Map<String, dynamic>) {
          main[key] = _mergeJson(main[key] as Map<String, dynamic>, value);
        } else {
          main[key] = value;
        }
      } else {
        main[key] = value;
      }
    });
    return main;
  }
}

/// 穿云 1.35.1：一次下载失败，以及换个 UA 值不值得再试（服务器回了错误码才值得）。
class _FetchFailure implements Exception {
  const _FetchFailure(this.failure, {required this.retryable});
  final ProfileFailure failure;
  final bool retryable;
}
