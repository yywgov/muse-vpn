import 'package:drift/drift.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/db/db.dart';
import 'package:hiddify/features/muse/data/secure_store.dart';
import 'package:hiddify/features/profile/model/profile_sort_enum.dart';
import 'package:hiddify/utils/utils.dart';

part 'profile_data_source.g.dart';

abstract interface class ProfileDataSource {
  Future<ProfileEntry?> getById(String id);
  Future<ProfileEntry?> getByUrl(String url);
  Future<ProfileEntry?> getByName(String name);
  Stream<ProfileEntry?> watchActiveProfile();
  Stream<int> watchProfilesCount();
  Stream<List<ProfileEntry>> watchAll({required ProfilesSort sort, required SortMode sortMode});
  Future<void> insert(ProfileEntriesCompanion entry);
  Future<void> edit(String id, ProfileEntriesCompanion entry);
  Future<void> deleteById(String id, bool isActive);

  /// 1.35.2 #2：把还是明文的订阅地址加密保存（启动时一次；密钥没就绪就什么都不做）。返回加密了几条。
  Future<int> sealPlainUrls();
}

Map<SortMode, OrderingMode> orderMap = {SortMode.ascending: OrderingMode.asc, SortMode.descending: OrderingMode.desc};

@DriftAccessor(tables: [ProfileEntries])
class ProfileDao extends DatabaseAccessor<Db> with _$ProfileDaoMixin, InfraLogger implements ProfileDataSource {
  ProfileDao(super.db);

  // 1.35.2 #2：订阅地址在库里是加密的（MuseSecureStore）；这一层以上看到的都是明文，写入时在这里加密。
  static ProfileEntry? _opened(ProfileEntry? e) =>
      e == null || !MuseSecureStore.isSealed(e.url) ? e : e.copyWith(url: Value(MuseSecureStore.openOrPlaceholder(e.url)));

  // 解不开的占位地址绝不写回库里（会盖掉原来的密文）：这一列不动
  static ProfileEntriesCompanion _sealed(ProfileEntriesCompanion c) {
    if (!c.url.present || c.url.value == null) return c;
    if (museUrlUnreadable(c.url.value)) return c.copyWith(url: const Value.absent());
    return c.copyWith(url: Value(MuseSecureStore.seal(c.url.value!)));
  }

  @override
  Future<ProfileEntry?> getById(String id) async {
    return _opened(await (profileEntries.select()..where((tbl) => tbl.id.equals(id))).getSingleOrNull());
  }

  @override
  Future<ProfileEntry?> getByUrl(String url) async {
    // 加密后不能在 SQL 里比较：逐条解开再比（订阅只有几条）；语义与原来的 LIKE '%url%' 相同
    final rows = await (select(profileEntries)..where((tbl) => tbl.url.isNotNull())).get();
    for (final r in rows) {
      final plain = MuseSecureStore.open(r.url);
      if (plain != null && plain.contains(url)) return _opened(r);
    }
    return null;
  }

  @override
  Future<ProfileEntry?> getByName(String name) async {
    return _opened(
      await (select(profileEntries)
            ..where((tbl) => tbl.name.equals(name))
            ..limit(1))
          .getSingleOrNull(),
    );
  }

  @override
  Stream<ProfileEntry?> watchActiveProfile() {
    return (profileEntries.select()
          ..where((tbl) => tbl.active.equals(true))
          ..limit(1))
        .watchSingleOrNull()
        .map(_opened)
        .distinct();
  }

  @override
  Future<int> sealPlainUrls() async {
    if (!MuseSecureStore.ready) return 0;
    var n = 0;
    await transaction(() async {
      final rows = await (select(profileEntries)..where((tbl) => tbl.url.isNotNull())).get();
      for (final r in rows) {
        final url = r.url!;
        if (url.isEmpty || MuseSecureStore.isSealed(url)) continue;
        final sealed = MuseSecureStore.seal(url);
        // 写入前确认能解回原文，才替换明文
        if (!MuseSecureStore.isSealed(sealed) || MuseSecureStore.open(sealed) != url) continue;
        await (update(profileEntries)..where((tbl) => tbl.id.equals(r.id))).write(ProfileEntriesCompanion(url: Value(sealed)));
        n++;
      }
    });
    return n;
  }

  @override
  Stream<int> watchProfilesCount() {
    final count = profileEntries.id.count();
    return (profileEntries.selectOnly()..addColumns([count])).map((exp) => exp.read(count)!).watchSingle().distinct();
  }

  @override
  Stream<List<ProfileEntry>> watchAll({required ProfilesSort sort, required SortMode sortMode}) {
    return (profileEntries.select()..orderBy([
          (tbl) => OrderingTerm(expression: tbl.active, mode: OrderingMode.desc),
          (tbl) => OrderingTerm(expression: tbl.pinned, mode: OrderingMode.desc),
          (tbl) {
            final trafficRatio = (tbl.download + tbl.upload) / tbl.total;
            final isExpired = tbl.expire.isSmallerOrEqualValue(DateTime.now());
            return OrderingTerm(
              expression:
                  (trafficRatio.isNull() | trafficRatio.isSmallerThanValue(1)) &
                  (isExpired.isNull() | isExpired.equals(false)),
              mode: OrderingMode.desc,
            );
          },
          switch (sort) {
            ProfilesSort.name => (tbl) => OrderingTerm(expression: tbl.name, mode: orderMap[sortMode]!),
            ProfilesSort.lastUpdate => (tbl) => OrderingTerm(expression: tbl.lastUpdate, mode: orderMap[sortMode]!),
          },
        ]))
        .watch()
        .map((rows) => [for (final r in rows) _opened(r)!]);
  }

  @override
  Future<void> insert(ProfileEntriesCompanion entry) async {
    await transaction(() async {
      if (entry.active.present && entry.active.value) {
        await update(profileEntries).write(const ProfileEntriesCompanion(active: Value(false)));
      }
      final name = StringBuffer(entry.name.value);
      while (await getByName(name.toString()) != null) {
        name.write('${randomInt(0, 9).run()}');
      }
      await into(profileEntries).insert(_sealed(entry).copyWith(name: Value(name.toString())));
    });
  }

  @override
  Future<void> edit(String id, ProfileEntriesCompanion entry) async {
    await transaction(() async {
      final profile = await (profileEntries.select()..where((tbl) => tbl.id.equals(id))).getSingleOrNull();
      if (profile == null) {
        loggy.info('profile with id : [$id] deleted');
        return;
      }
      if (entry.active.present && entry.active.value) {
        await update(profileEntries).write(const ProfileEntriesCompanion(active: Value(false)));
      }
      await (update(profileEntries)..where((tbl) => tbl.id.equals(id))).write(_sealed(entry));
    });
  }

  @override
  Future<void> deleteById(String id, bool isActive) async {
    await transaction(() async {
      await (delete(profileEntries)..where((tbl) => tbl.id.equals(id))).go();

      if (isActive) {
        final profiles = await (profileEntries.select()..where((tbl) => tbl.id.equals(id).not())).get();
        if (profiles.isEmpty) return;
        final prof = profiles.first;
        await (update(
          profileEntries,
        )..where((tbl) => tbl.id.equals(prof.id))).write(const ProfileEntriesCompanion(active: Value(true)));
      }
    });
  }
}
