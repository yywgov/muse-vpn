import 'package:hiddify/features/muse/logic/speed_tools.dart';
import 'dart:async';
import 'dart:io';

import 'package:basic_utils/basic_utils.dart';
import 'package:flutter/services.dart';
import 'package:grpc/grpc.dart';
import 'package:hiddify/core/model/directories.dart';
import 'package:hiddify/core/utils/laststeam.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface.dart';
import 'package:hiddify/hiddifycore/core_interface/mtls_channel_cred.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore_service.pbgrpc.dart';
import 'package:hiddify/hiddifycore/generated/v2/hello/hello.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hello/hello_service.pbgrpc.dart';
import 'package:hiddify/singbox/model/core_status.dart';

import 'package:hiddify/utils/utils.dart';
import 'package:rxdart/rxdart.dart';

class CoreInterfaceMobile extends CoreInterface with InfraLogger {
  static const channelPrefix = "com.hiddify.app";
  static const methodChannel = MethodChannel("$channelPrefix/method");
  static const statusChannel = EventChannel("$channelPrefix/service.status", JSONMethodCodec());
  static const alertsChannel = EventChannel("$channelPrefix/service.alerts", JSONMethodCodec());

  late Uint8List serverPublicKey;
  static final cert = CryptoUtils.generateEcKeyPair();

  static const portBack = 17079;
  static const portFront = 17078;

  bool _isBgClientAvailable = false;
  bool _debug = false;

  late LastStream<CoreStatus> _status;
  @override
  Future<String> setup(Directories directories, bool debug, int mode) async {
    final channelOption = [1, 2].contains(mode)
        ? MTLSChannelCredentials(serverPublicKey: serverPublicKey, clientKey: cert)
        : const ChannelCredentials.insecure();
    _debug = debug;
    // Muse VPN: the core rejects gRPC calls without the per-process token.
    final token = await methodChannel.invokeMethod<String>("get_grpc_token") ?? "";
    final callOptions = CallOptions(metadata: {"x-muse-token": token});
    final helloClient = HelloClient(
      ClientChannel(
        '127.0.0.1',
        port: portFront,
        options: ChannelOptions(credentials: channelOption),
      ),
      options: callOptions,
    );
    final status = statusChannel.receiveBroadcastStream().map(CoreStatus.fromEvent);
    final alerts = alertsChannel.receiveBroadcastStream().map(CoreStatus.fromEvent);

    _status = LastStream(ValueConnectableStream(Rx.merge([status, alerts])).autoConnect());
    try {
      await helloClient.sayHello(HelloRequest(name: "test"));
      loggy.info("core is already started!");
    } catch (e) {
      //core is not started yet

      await methodChannel.invokeMethod("setup", {
        "baseDir": directories.baseDir.path,
        "workingDir": directories.workingDir.path,
        "tempDir": directories.tempDir.path,
        "grpcPort": portFront,
        "mode": mode,
        "debug": debug,
      });
      final res = await helloClient.sayHello(HelloRequest(name: "test"));
      loggy.info(res.toString());
    }

    // serverPublicKey = await methodChannel.invokeMethod<Uint8List>("get_grpc_server_public_key") ?? Uint8List.fromList([]);
    // await methodChannel.invokeMethod(
    //   "add_grpc_client_public_key",
    //   {
    //     "clientPublicKey": ascii.encode(CryptoUtils.encodeEcPublicKeyToPem(cert.publicKey as ECPublicKey)),
    //   },
    // );
    // serverPublicKey = X509Utils.x509CertificateFromPem(String.fromCharCodes(serverPublicKey));
    // var chanelOption = ChannelOptions(
    //   credentials: MTLSChannelCredentials(serverPublicKey: serverPublicKey, clientPrivateKey: cert.privateKey as ECPrivateKey),
    // );
    fgClient = CoreClient(
      ClientChannel(
        '127.0.0.1',
        port: portFront,
        options: ChannelOptions(credentials: channelOption),
      ),
      options: callOptions,
    );

    bgClient = CoreClient(
      ClientChannel(
        '127.0.0.1',
        port: portBack,
        options: ChannelOptions(credentials: channelOption),
      ),
      options: callOptions,
    );
    // await start("/sdcard/Android/data/app.hiddify.com/files/configs/cdc633e9-8cfc-4a67-948d-009f779a5c91.json", "hiddify");
    return "";
  }

  @override
  Future<CoreStatus> setupBackground(String path, String name, {Map<String, Object> extras = const {}}) async {
    // if (!await waitUntilPort(portBack, false, stop)) return const CoreStatus.stopped(alert: CoreAlert.createService);
    // 穿云 1.12.1: the background core of an earlier start (widget / quick tile / boot / a failed
    // start) may still hold 17079. Ask once more to release it before giving up, and say why.
    if (!await stop() && !await stop()) return const CoreStatus.stopped(alert: CoreAlert.createService, message: bgPortBusyMessage);
    _status.clean();
    await methodChannel.invokeMethod("start", {
      "path": path,
      "name": name,
      "grpcPort": portBack,
      "startBg": true,
      "debug": _debug,
      // 穿云 1.7.0: 内核 choice (+ what 兼容内核 needs), read again at every connect
      ...extras,
    });

    _isBgClientAvailable = true;
    loggy.info("Waiting for starting core");
    // 穿云 1.2.4: stop waiting as soon as the service reports started. The old loop's `break`
    // only left the switch, so every connect sat through all 20 rounds (4 s or more).
    waitStart:
    for (var i = 0; i < 40; i++) {
      try {
        final res = await _status.get(timeout: const Duration(seconds: 1));

        switch (res) {
          case CoreStarted() || CoreHotReloading():
            break waitStart;
          case CoreStopped():
            if (res.alert != null) {
              return res;
            }

          case CoreStopping():
          case CoreStarting():
        }
        // 1.35.1 需求 18：25 → 50 → 100 ms 逐步放宽（内核通常一两百毫秒就起来，不必每次先等满 100 ms）
        await Future.delayed(museConnectPollDelay(i));
      } on TimeoutException {
        // just retry
      }
    }
    loggy.info("Waiting for starting core finished");

    if (!await waitUntilPort(portBack, true, null)) {
      await stopMethodChannel();
      return const CoreStatus.stopped(alert: CoreAlert.startService, message: "后台内核仍在启动，请稍后再试");
    }
    return const CoreStarted();
  }

  @override
  Future<bool> stop() async {
    await stopMethodChannel();
    // 1.13.0: the service gives the core 10 s to stop, then releases 17079 itself; the old wait
    // (20 quick tries, about 2 s) gave up long before that
    if (!await waitUntilPortFor(portBack, false, bgStopWait)) {
      return false;
    }

    _isBgClientAvailable = false;
    return true;
  }

  Future stopMethodChannel() async {
    await methodChannel.invokeMethod("stop");
  }

  @override
  Future<bool> isBgClientAvailable() async {
    return _isBgClientAvailable;
  }

  @override
  Future<bool> resetTunnel() async {
    await methodChannel.invokeMethod("reset");
    return true;
  }

  @override
  Future<bool> isActiveFg() async {
    return await isPortOpen("127.0.0.1", portFront);
  }

  @override
  Future<bool> isActiveBg() async {
    return await isPortOpen("127.0.0.1", portBack);
  }
}

/// 穿云 1.12.1: shown when the previous background core never released its port.
const bgPortBusyMessage = "上一次的后台连接没有退出（端口 17079 仍被占用）。请在系统设置里「强行停止」穿云后再连接";

/// 1.13.0: how long an in-app stop waits for 17079 to close: the service's 10 s stop limit
/// (CoreStop.TIMEOUT_MILLIS) plus the port release after it.
const bgStopWait = Duration(seconds: 12);

/// Waits until [port] is open (or closed) for at most [within]; returns as soon as it is.
Future<bool> waitUntilPortFor(int port, bool isOpen, Duration within) async {
  final until = DateTime.now().add(within);
  while (true) {
    if (await isPortOpen("127.0.0.1", port) == isOpen) return true;
    if (!DateTime.now().isBefore(until)) return false;
    await Future.delayed(const Duration(milliseconds: 200));
  }
}

Future<bool> waitUntilPort(
  int portNumber,
  bool isOpen,
  Future Function()? callFunctionAfterEachFail, {
  int maxTry = 23,
}) async {
  for (var i = 0; i < maxTry; i++) {
    if (await isPortOpen("127.0.0.1", portNumber) == isOpen) {
      return true;
    }
    if (callFunctionAfterEachFail != null) {
      await callFunctionAfterEachFail();
    }

    // 1.35.1 需求 18：25 → 50 → 100 ms；前几次间隔缩短，多给几次机会，总等待不少于原来
    await Future.delayed(museConnectPollDelay(i));
  }
  return false;
}

Future<bool> isPortOpen(String host, int port, {Duration timeout = const Duration(milliseconds: 300)}) async {
  try {
    final socket = await Socket.connect(host, port, timeout: timeout);
    await socket.close();
    return true;
  } on SocketException catch (_) {
    return false;
  } catch (_) {
    return false;
  }
}
