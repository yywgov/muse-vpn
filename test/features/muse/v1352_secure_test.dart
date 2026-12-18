// 穿云 1.35.2 第二批 #2：订阅地址加密保存——启动迁移、往返、解密失败兜底（不删订阅、中文提示重新导入）。
// 系统密钥库（Android Keystore / Windows DPAPI）在测试里用假的包装函数代替。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/features/muse/data/secure_store.dart';
import 'package:hiddify/features/profile/data/profile_data_source.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_sort_enum.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _url = 'https://sub.example.com/api/v1/client/subscribe?token=abc123secret';

// 假密钥库：异或 + 校验字节；[broken] 时解不开（模拟换机 / 系统密钥库被清）
var _broken = false;
Future<Uint8List?> _wrap(Uint8List d) async => Uint8List.fromList([0x5a, ...d.map((b) => b ^ 0x37)]);
Future<Uint8List?> _unwrap(Uint8List d) async =>
    _broken || d.isEmpty || d.first != 0x5a ? null : Uint8List.fromList(d.sublist(1).map((b) => b ^ 0x37).toList());

ProfileEntriesCompanion _row(String id, String url, {bool active = false}) => ProfileEntriesCompanion.insert(
  id: id,
  type: ProfileType.remote,
  active: active,
  name: 'sub-$id',
  url: Value(url),
  lastUpdate: DateTime(2026, 12, 18),
);

Future<String?> _rawUrl(Db db, String id) async =>
    (await (db.select(db.profileEntries)..where((t) => t.id.equals(id))).getSingle()).url;

void main() {
  setUp(() {
    MuseSecureStore.debugReset();
    MuseSecureStore.debugWrap = _wrap;
    MuseSecureStore.debugUnwrap = _unwrap;
    _broken = false;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(MuseSecureStore.debugReset);

  test('往返：加密后不是明文、能解回；每次随机 nonce；明文旧数据原样读', () async {
    final prefs = await SharedPreferences.getInstance();
    expect(await MuseSecureStore.init(prefs), isTrue);
    expect(prefs.getString(museSubKeyPrefsKey), isNotEmpty);
    final a = MuseSecureStore.seal(_url);
    final b = MuseSecureStore.seal(_url);
    expect(a, startsWith(museSealedPrefix));
    expect(a.contains('abc123secret'), isFalse);
    expect(a, isNot(b));
    expect(MuseSecureStore.open(a), _url);
    expect(MuseSecureStore.open(b), _url);
    expect(MuseSecureStore.open(_url), _url);
    expect(MuseSecureStore.seal(a), a, reason: '已加密的不再套一层');
    // 篡改一个字节 → 解不开（GCM 校验），返回 null 不抛
    final raw = base64Decode(a.substring(museSealedPrefix.length));
    raw[raw.length - 1] ^= 0x01;
    final bad = '$museSealedPrefix${base64Encode(raw)}';
    expect(MuseSecureStore.open(bad), isNull);
    // 重启后用同一把包装密钥打开
    MuseSecureStore.debugReset();
    MuseSecureStore.debugWrap = _wrap;
    MuseSecureStore.debugUnwrap = _unwrap;
    expect(await MuseSecureStore.init(prefs), isTrue);
    expect(MuseSecureStore.open(a), _url);
  });

  test('迁移：启动时把明文地址加密（库里不再有明文），上层读到的仍是原地址；重复迁移不变', () async {
    final db = Db(NativeDatabase.memory());
    addTearDown(db.close);
    final dao = ProfileDao(db);
    // 1.35.1 的旧库：明文
    await db.into(db.profileEntries).insert(_row('a', _url, active: true));
    await db.into(db.profileEntries).insert(_row('b', 'https://two.example.org/s?k=zz9'));
    final prefs = await SharedPreferences.getInstance();
    expect(await museSecureBoot(prefs, dao.sealPlainUrls), 2);
    expect(await _rawUrl(db, 'a'), startsWith(museSealedPrefix));
    expect((await _rawUrl(db, 'a'))!.contains('abc123secret'), isFalse);
    expect((await dao.getById('a'))!.url, _url);
    expect((await dao.getByUrl('two.example.org'))!.id, 'b');
    expect((await dao.watchActiveProfile().first)!.url, _url);
    final all = await dao.watchAll(sort: ProfilesSort.name, sortMode: SortMode.ascending).first;
    expect(all.map((e) => e.url), [_url, 'https://two.example.org/s?k=zz9']);
    final before = await _rawUrl(db, 'a');
    expect(await museSecureBoot(prefs, dao.sealPlainUrls), 0);
    expect(await _rawUrl(db, 'a'), before);
    // 新写入（导入 / 更新）直接加密
    await dao.insert(_row('c', 'https://three.example.net/x?t=q'));
    expect(await _rawUrl(db, 'c'), startsWith(museSealedPrefix));
    await dao.edit('c', const ProfileEntriesCompanion(url: Value('https://three.example.net/y')));
    expect(await _rawUrl(db, 'c'), startsWith(museSealedPrefix));
    expect((await dao.getById('c'))!.url, 'https://three.example.net/y');
  });

  test('密钥库不可用：不迁移、明文照常可用，不新建也不覆盖旧包装密钥', () async {
    final db = Db(NativeDatabase.memory());
    addTearDown(db.close);
    final dao = ProfileDao(db);
    await db.into(db.profileEntries).insert(_row('a', _url));
    MuseSecureStore.debugWrap = (_) async => null;
    final prefs = await SharedPreferences.getInstance();
    expect(await museSecureBoot(prefs, dao.sealPlainUrls), 0);
    expect(MuseSecureStore.ready, isFalse);
    expect(prefs.getString(museSubKeyPrefsKey), isNull);
    expect(await _rawUrl(db, 'a'), _url);
    expect((await dao.getById('a'))!.url, _url);
    // 密钥库卡住也不拖住启动
    MuseSecureStore.debugReset();
    MuseSecureStore.debugWrap = (_) => Completer<Uint8List?>().future;
    final sw = Stopwatch()..start();
    expect(await museSecureBoot(prefs, dao.sealPlainUrls, timeout: const Duration(milliseconds: 200)), 0);
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });

  test('解密失败兜底：订阅保留、显示占位与中文提示；更新订阅不下载并提示重新导入；占位不会写回盖掉密文', () async {
    final db = Db(NativeDatabase.memory());
    addTearDown(db.close);
    final dao = ProfileDao(db);
    await db.into(db.profileEntries).insert(_row('a', _url, active: true));
    final prefs = await SharedPreferences.getInstance();
    expect(await museSecureBoot(prefs, dao.sealPlainUrls), 1);
    final sealed = await _rawUrl(db, 'a');
    final wrapped = prefs.getString(museSubKeyPrefsKey);
    // 换了系统密钥（例如恢复到新手机）：包装密钥解不开
    MuseSecureStore.debugReset();
    MuseSecureStore.debugWrap = _wrap;
    MuseSecureStore.debugUnwrap = _unwrap;
    _broken = true;
    expect(await museSecureBoot(prefs, dao.sealPlainUrls), 0);
    expect(prefs.getString(museSubKeyPrefsKey), wrapped, reason: '暂时打不开时不新建、不覆盖');
    final e = await dao.getById('a');
    expect(e, isNotNull, reason: '订阅不删');
    expect(e!.name, 'sub-a');
    expect(e.url, museUnreadableUrl);
    expect(museUrlUnreadable(e.url), isTrue);
    expect(museUnreadableHint, contains('重新导入该订阅'));
    expect(RegExp(r'[A-Za-z]{4,}').hasMatch(museUnreadableHint), isFalse, reason: '提示全中文');
    // 界面把占位原样写回（例如改名保存）时，库里的密文不变
    await dao.edit('a', ProfileEntriesCompanion(name: const Value('改名'), url: Value(e.url)));
    expect(await _rawUrl(db, 'a'), sealed);
    expect((await dao.getById('a'))!.name, '改名');
    // 占位不会被当成某个地址匹配到
    expect(await dao.getByUrl('example.com'), isNull);
  });

  test('接线：bootstrap 在读订阅库之前初始化并迁移；仓库拦下占位地址；订阅列表显示提示', () {
    String read(String p) => File(p).readAsStringSync();
    final boot = read('lib/bootstrap.dart');
    final i = boot.indexOf('museSecureBoot(');
    expect(i, greaterThan(0));
    expect(i, lessThan(boot.indexOf('profileRepositoryProvider.future')));
    expect(i, lessThan(boot.indexOf('activeProfileProvider.future')));
    expect(read('lib/features/profile/data/profile_repository.dart'), contains('museUrlUnreadable(url)'));
    expect(read('lib/features/profile/data/profile_repository.dart'), contains('ProfileFailure.invalidUrl(museUnreadableHint)'));
    expect(read('lib/features/muse/nodes/subs_sheet.dart'), contains('subs_url_unreadable_'));
    // 平台通道：Android Keystore 与 Windows DPAPI，Windows 编译时链接 crypt32
    expect(read('android/app/src/main/kotlin/com/hiddify/hiddify/ChuanyunSecure.kt'), contains('AndroidKeyStore'));
    expect(read('android/app/src/main/kotlin/com/hiddify/hiddify/ChuanyunHandler.kt'), contains('ChuanyunSecure.channelName'));
    expect(read('windows/runner/secure_channel.cpp'), contains('CryptProtectData'));
    expect(read('windows/runner/CMakeLists.txt'), contains('secure_channel.cpp'));
    expect(read('windows/runner/CMakeLists.txt'), contains('crypt32.lib'));
    expect(read('windows/runner/flutter_window.cpp'), contains('RegisterChuanyunSecureChannel'));
  });

}
