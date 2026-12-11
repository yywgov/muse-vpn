// 穿云 1.5.0 #24 - 下载测速: downloads through the app's own local port (so through the node in use)
// and reports the speed. Only for the node in use: testing another one would mean switching the
// connection. Nothing runs unless the user taps the button.
//
// 1.25.0（用户 2026-12-11「测速要真实且快」）：
//   * 4 条连接同时下载（网页、视频、更新都是多连接；单条 TCP 在高延迟线路上受窗口限制，测出来偏低）；
//   * 计时从第一个字节到达算起，去掉握手（首包时间另报「首包」）；再去掉前 [museSpeedRamp] 的爬坡段，
//     只用稳定段的平均值——不报峰值；
//   * 最多测 [museSpeedWindow]（8 秒）的稳定段，每 500 ms 看一次，连续 4 个读数彼此相差不到 10 % 且已测满
//     3 秒就提前停（快）；下载完了也停。总时长有上限 [MuseSpeedTest.timeout]，总流量最多 [museSpeedMaxBytes]。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

/// Where the test downloads from (a speed-test endpoint that serves exactly the bytes asked for).
/// 1.25.0: each of the parallel connections asks for up to 25 MB; the test stops by time, not size.
const museSpeedTestUrl = 'https://speed.cloudflare.com/__down?bytes=25000000';
const museSpeedTestBytes = 25000000;

/// 1.25.0: parallel connections
const museSpeedStreams = 4;

/// 1.25.0: the warm-up after the first byte that is left out of the average (TCP slow start)
const museSpeedRamp = Duration(milliseconds: 800);

/// 1.25.0: longest steady part measured
const museSpeedWindow = Duration(seconds: 8);

/// 1.25.0: steady reading — this many 500 ms rates within [museSpeedStableSpread] of each other,
/// after at least [museSpeedMinSteady] of steady measuring
const museSpeedStableSamples = 4;
const museSpeedStableSpread = 0.10;
const museSpeedMinSteady = Duration(seconds: 3);
const museSpeedTick = Duration(milliseconds: 500);

/// 1.25.0: the test stops once this much arrived (mobile data: never more than 40 MB per test)
const museSpeedMaxBytes = 40000000;

class MuseSpeedTestException implements Exception {
  const MuseSpeedTestException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 1.25.0: one result — the steady download speed and the time to the first byte.
class MuseSpeedResult {
  const MuseSpeedResult({required this.bytesPerSecond, required this.firstByte, required this.streams, required this.stoppedEarly});

  final double bytesPerSecond;

  /// from the request to the first byte of any connection (handshakes through the node included)
  final Duration firstByte;

  /// connections that delivered data
  final int streams;

  /// stopped because the reading was steady (before [museSpeedWindow])
  final bool stoppedEarly;
}

/// 1.25.0 pure: whether the last [museSpeedStableSamples] rates are within [museSpeedStableSpread]
/// of their mean (tested in v1250_speed_test).
bool museSpeedSteady(List<double> rates) {
  if (rates.length < museSpeedStableSamples) return false;
  final last = rates.sublist(rates.length - museSpeedStableSamples);
  final mean = last.reduce((a, b) => a + b) / last.length;
  if (mean <= 0) return false;
  return last.every((r) => (r - mean).abs() / mean <= museSpeedStableSpread);
}

/// 1.25.0 pure: the reported speed — bytes after the warm-up over the time after the warm-up; when
/// the download ended inside the warm-up (a very fast or very short download), everything since the
/// first byte.
double museSpeedAverage({required int totalBytes, required int bytesAtRampEnd, required Duration sinceFirstByte, Duration ramp = museSpeedRamp}) {
  final steady = sinceFirstByte - ramp;
  if (steady.inMilliseconds >= 300 && totalBytes > bytesAtRampEnd) {
    return (totalBytes - bytesAtRampEnd) / (steady.inMicroseconds / 1e6);
  }
  final all = sinceFirstByte.inMicroseconds / 1e6;
  return all <= 0 ? 0 : totalBytes / all;
}

/// One download test; [cancel] stops it (the future then completes with an error).
class MuseSpeedTest {
  MuseSpeedTest({
    required this.port,
    this.url = museSpeedTestUrl,
    this.timeout = const Duration(seconds: 15),
    this.streams = museSpeedStreams,
    this.window = museSpeedWindow,
  });

  final int port;
  final String url;

  /// the whole test at most (connecting included)
  final Duration timeout;
  final int streams;
  final Duration window;
  HttpClient? _client;
  bool _cancelled = false;

  /// Bytes per second (steady part, see the file header).
  Future<double> run() async => (await measure()).bytesPerSecond;

  Future<MuseSpeedResult> measure() async {
    final client = HttpClient()
      ..findProxy = ((_) => 'PROXY 127.0.0.1:$port')
      ..connectionTimeout = const Duration(seconds: 8)
      ..maxConnectionsPerHost = streams;
    _client = client;
    final watch = Stopwatch()..start();
    var total = 0;
    Duration? firstAt;
    int? bytesAtRampEnd;
    // when the warm-up mark was taken (the first tick after the warm-up, not the warm-up's end)
    var rampAt = museSpeedRamp;
    final done = Completer<void>();
    final errors = <Object>[];
    var delivered = 0;
    var finished = 0;
    final subs = <StreamSubscription<List<int>>>[];

    void finishIfAllDone() {
      if (finished >= streams && !done.isCompleted) done.complete();
    }

    Future<void> one() async {
      var got = false;
      try {
        final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
        final res = await req.close().timeout(timeout);
        if (res.statusCode != 200) throw MuseSpeedTestException('HTTP ${res.statusCode}');
        final ended = Completer<void>();
        subs.add(
          res.listen(
            (chunk) {
              if (!got) {
                got = true;
                delivered++;
              }
              firstAt ??= watch.elapsed;
              total += chunk.length;
            },
            onError: (Object e) {
              if (!ended.isCompleted) ended.completeError(e);
            },
            onDone: () {
              if (!ended.isCompleted) ended.complete();
            },
            cancelOnError: true,
          ),
        );
        await ended.future;
      } catch (e) {
        errors.add(e);
      } finally {
        finished++;
        finishIfAllDone();
      }
    }

    for (var i = 0; i < streams; i++) {
      unawaited(one());
    }

    // sample every tick: warm-up mark, steady check, window / timeout
    final rates = <double>[];
    var lastBytes = 0;
    var early = false;
    final ticker = Timer.periodic(museSpeedTick, (t) {
      if (done.isCompleted) return;
      final first = firstAt;
      if (_cancelled || watch.elapsed >= timeout || total >= museSpeedMaxBytes) {
        done.complete();
        return;
      }
      if (first == null) return;
      final since = watch.elapsed - first;
      if (since < museSpeedRamp) return;
      if (bytesAtRampEnd == null) {
        bytesAtRampEnd = total;
        rampAt = since;
        lastBytes = total;
        return;
      }
      rates.add((total - lastBytes) / (museSpeedTick.inMicroseconds / 1e6));
      lastBytes = total;
      final steadyFor = since - rampAt;
      if (steadyFor >= museSpeedMinSteady && museSpeedSteady(rates)) {
        early = true;
        done.complete();
      } else if (steadyFor >= window) {
        done.complete();
      }
    });

    try {
      await done.future;
    } finally {
      ticker.cancel();
      watch.stop();
      for (final s in subs) {
        unawaited(s.cancel());
      }
      client.close(force: true);
      _client = null;
    }
    if (_cancelled) throw const MuseSpeedTestException('已取消');
    final first = firstAt;
    if (first == null || total == 0) {
      if (watch.elapsed >= timeout) throw const MuseSpeedTestException('超时');
      throw MuseSpeedTestException(_describe(errors));
    }
    final since = watch.elapsed - first;
    if (total < 256 * 1024 && since < const Duration(seconds: 1) && errors.length >= streams) {
      throw MuseSpeedTestException(_describe(errors));
    }
    final bps = museSpeedAverage(totalBytes: total, bytesAtRampEnd: bytesAtRampEnd ?? total, sinceFirstByte: since, ramp: rampAt);
    if (bps <= 0) throw const MuseSpeedTestException('没有收到数据');
    return MuseSpeedResult(bytesPerSecond: bps, firstByte: first, streams: math.max(delivered, 1), stoppedEarly: early);
  }

  static String _describe(List<Object> errors) {
    for (final e in errors) {
      if (e is MuseSpeedTestException) return e.message;
    }
    for (final e in errors) {
      if (e is TimeoutException) return '超时';
      if (e is SocketException) return '连接失败：${e.osError?.message ?? e.message}';
      if (e is HttpException) return '下载失败：${e.message}';
    }
    return '没有收到数据';
  }

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }
}
