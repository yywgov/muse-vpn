// 穿云 1.35.2 #2 - 订阅地址（含密钥）加密保存。
// 信封加密：一把随机的 AES-256 数据密钥只在内存里用，落盘的是被系统密钥库包起来的样子——Android Keystore
// （不可导出的 AES/GCM 密钥）/ Windows DPAPI（当前用户），都走自写平台通道 com.chuanyun.app/secure
// （android/.../ChuanyunSecure.kt、windows/runner/secure_channel.cpp），不加依赖（AES-GCM 用已有的 pointycastle）。
// 订阅地址存为 `enc1:<base64(nonce 12 + 密文 + tag 16)>`；旧的明文地址启动时迁移（迁移前后都能读）。
// 兜底：系统密钥库暂时打不开时不新建密钥、不覆盖旧的包装密钥（下次启动再试），新保存的地址暂存明文；
// 某条地址解不开时订阅本身（名称、节点、流量信息）照常保留和使用，只是「更新订阅」需要重新粘贴链接。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 包装后的数据密钥在偏好里的键。
const museSubKeyPrefsKey = 'muse_sub_key_wrapped';

/// 加密后地址的前缀。
const museSealedPrefix = 'enc1:';

/// 解不开的地址在界面上 / 下载时显示成这个（不是合法地址；更新订阅前就拦下，提示重新导入）。
const museUnreadableUrl = 'chuanyun-unreadable://订阅地址无法读取，请重新导入该订阅';

/// 解不开时给用户看的中文提示（订阅不删）。
const museUnreadableHint = '订阅地址无法读取，请重新导入该订阅（订阅和节点都还在，不会被删除）';

/// 这个地址是不是「解不开」的占位。
bool museUrlUnreadable(String? url) => url != null && url.startsWith('chuanyun-unreadable:');

/// 启动时、订阅库第一次被读之前调用：初始化密钥库（最多等 [timeout]），就绪后把旧的明文地址迁移成密文。
/// 从不抛错；返回迁移了几条（密钥库不可用时 0，地址照旧明文可用，下次启动再试）。
Future<int> museSecureBoot(
  SharedPreferences prefs,
  Future<int> Function() sealPlainUrls, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  try {
    final ok = await MuseSecureStore.init(prefs).timeout(timeout, onTimeout: () => false);
    if (!ok) return 0;
    return await sealPlainUrls();
  } catch (e) {
    MuseSecureStore.lastError ??= '$e';
    return 0;
  }
}

typedef MuseKeyWrap = Future<Uint8List?> Function(Uint8List data);

abstract final class MuseSecureStore {
  static const channel = MethodChannel('com.chuanyun.app/secure');

  static Uint8List? _key;

  /// 数据密钥已就绪（地址会被加密）。
  static bool get ready => _key != null;

  /// 上次初始化没成功的原因（诊断用，不含任何密钥）。
  static String? lastError;

  /// 测试用：替换平台通道。
  @visibleForTesting
  static MuseKeyWrap? debugWrap;
  @visibleForTesting
  static MuseKeyWrap? debugUnwrap;

  @visibleForTesting
  static void debugReset() {
    _key = null;
    lastError = null;
    debugWrap = null;
    debugUnwrap = null;
  }

  static Future<Uint8List?> _platform(String method, Uint8List data) async {
    final override = method == 'wrap' ? debugWrap : debugUnwrap;
    if (override != null) return override(data);
    try {
      return await channel.invokeMethod<Uint8List>(method, {'data': data});
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      lastError = '${e.code}: ${e.message}';
      return null;
    }
  }

  /// 启动时调用一次：读出（或第一次生成）数据密钥。返回是否就绪。从不抛错。
  static Future<bool> init(SharedPreferences prefs) async {
    if (_key != null) return true;
    try {
      final saved = prefs.getString(museSubKeyPrefsKey);
      if (saved != null && saved.isNotEmpty) {
        final key = await _platform('unwrap', base64Decode(saved));
        if (key == null || key.length != 32) {
          // 打不开：保留旧的包装密钥（可能只是暂时的），不新建，下次启动再试
          lastError ??= '系统密钥库暂时无法解开订阅密钥';
          return false;
        }
        _key = key;
        return true;
      }
      final rnd = Random.secure();
      final key = Uint8List.fromList(List<int>.generate(32, (_) => rnd.nextInt(256)));
      final wrapped = await _platform('wrap', key);
      if (wrapped == null || wrapped.isEmpty) {
        lastError ??= '系统密钥库不可用';
        return false;
      }
      // 先确认包装后能解开，再保存
      final back = await _platform('unwrap', wrapped);
      if (back == null || !listEquals(back, key)) {
        lastError = '系统密钥库校验失败';
        return false;
      }
      await prefs.setString(museSubKeyPrefsKey, base64Encode(wrapped));
      _key = key;
      return true;
    } catch (e) {
      lastError = '$e';
      return false;
    }
  }

  static bool isSealed(String? value) => value != null && value.startsWith(museSealedPrefix);

  /// 保存前：密钥就绪就加密；没就绪（兜底）原样保存，下次启动迁移时再加密。
  static String seal(String plain) {
    final key = _key;
    if (key == null || plain.isEmpty || isSealed(plain)) return plain;
    final rnd = Random.secure();
    final nonce = Uint8List.fromList(List<int>.generate(12, (_) => rnd.nextInt(256)));
    final c = GCMBlockCipher(AESEngine())..init(true, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));
    final out = c.process(Uint8List.fromList(utf8.encode(plain)));
    return '$museSealedPrefix${base64Encode([...nonce, ...out])}';
  }

  /// 读取后：明文（旧数据）原样返回；加密的解开；解不开返回 null（调用方兜底，不丢订阅）。
  static String? open(String? stored) {
    if (stored == null || !isSealed(stored)) return stored;
    final key = _key;
    if (key == null) return null;
    try {
      final raw = base64Decode(stored.substring(museSealedPrefix.length));
      if (raw.length < 12 + 16) return null;
      final c = GCMBlockCipher(AESEngine())..init(false, AEADParameters(KeyParameter(key), 128, raw.sublist(0, 12), Uint8List(0)));
      return utf8.decode(c.process(raw.sublist(12)));
    } catch (_) {
      return null;
    }
  }

  /// 给界面 / 下载用：解不开时返回 [museUnreadableUrl]。
  static String openOrPlaceholder(String? stored) => open(stored) ?? museUnreadableUrl;
}
