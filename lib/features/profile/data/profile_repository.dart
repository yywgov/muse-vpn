import 'package:hiddify/features/muse/logic/import_file.dart';
import 'package:hiddify/features/muse/logic/import_rescue.dart';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/db/db.dart';

import 'package:hiddify/core/utils/exception_handler.dart';
import 'package:hiddify/features/muse/logic/compat_profile.dart';
import 'package:hiddify/features/muse/logic/sub_guard.dart';
import 'package:hiddify/features/profile/data/profile_data_mapper.dart';
import 'package:hiddify/features/muse/data/secure_store.dart';
import 'package:hiddify/features/profile/data/profile_data_source.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/profile/data/profile_path_resolver.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_failure.dart';
import 'package:hiddify/features/profile/model/profile_sort_enum.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/hiddifycore/hiddify_core_service.dart';
import 'package:hiddify/utils/custom_loggers.dart';
import 'package:uuid/uuid.dart';

abstract interface class ProfileRepository {
  TaskEither<ProfileFailure, Unit> init();
  TaskEither<ProfileFailure, ProfileEntity?> getById(String id);
  TaskEither<ProfileFailure, Unit> setAsActive(String id);
  TaskEither<ProfileFailure, Unit> setPinned(String id, bool pinned);
  TaskEither<ProfileFailure, Unit> deleteById(String id, bool isActive);
  Stream<Either<ProfileFailure, ProfileEntity?>> watchActiveProfile();
  Stream<Either<ProfileFailure, bool>> watchHasAnyProfile();
  Stream<Either<ProfileFailure, List<ProfileEntity>>> watchAll({
    ProfilesSort sort = ProfilesSort.lastUpdate,
    SortMode sortMode = SortMode.ascending,
  });
  /// 1.14.0 R15: an update that brings back nothing usable keeps the saved nodes; [force] lets a
  /// steep drop in node count through (the user confirmed it).
  TaskEither<ProfileFailure, Unit> upsertRemote(String url, {UserOverride? userOverride, CancelToken? cancelToken, bool force = false});
  TaskEither<ProfileFailure, Unit> addLocal(String content, {UserOverride? userOverride});
  TaskEither<ProfileFailure, Unit> offlineUpdate(ProfileEntity nProfile, String nContent);
  TaskEither<ProfileFailure, Unit> validateConfig(String path, String tempPath, String? profileOverride, bool debug);
  TaskEither<ProfileFailure, String> generateConfig(String id);
  TaskEither<ProfileFailure, String> getRawConfig(String id);
}

class ProfileRepositoryImpl with ExceptionHandler, InfraLogger implements ProfileRepository {
  ProfileRepositoryImpl({
    required ProfileDataSource profileDataSource,
    required ProfilePathResolver profilePathResolver,
    required HiddifyCoreService singbox,
    required ConfigOptionRepository configOptionRepository,
    required ProfileParser profileParser,
    // 穿云 1.7.0 M3-4: Android with 兼容内核 chosen saves subscriptions as they came
    // (compat_profile.dart); everywhere else the core that is loaded checks and saves them.
    bool Function()? compatSavesAsIs,
    MuseCompatProfileStore compatStore = const MuseCompatProfileStore(),
  }) : _compatSavesAsIs = compatSavesAsIs ?? _never,
       _compatStore = compatStore,
       _profileParser = profileParser,
       _configOptionRepo = configOptionRepository,
       _singbox = singbox,
       _profilePathResolver = profilePathResolver,
       _profileDataSource = profileDataSource;

  final ProfileDataSource _profileDataSource;
  final ProfilePathResolver _profilePathResolver;
  final HiddifyCoreService _singbox;
  final ConfigOptionRepository _configOptionRepo;
  final ProfileParser _profileParser;
  final bool Function() _compatSavesAsIs;
  final MuseCompatProfileStore _compatStore;

  static bool _never() => false;

  @override
  TaskEither<ProfileFailure, Unit> init() {
    return exceptionHandler(() async {
      if (!kIsWeb) {
        if (!await _profilePathResolver.directory.exists()) {
          await _profilePathResolver.directory.create(recursive: true);
        }
      }

      return right(unit);
    }, ProfileUnexpectedFailure.new);
  }

  @override
  TaskEither<ProfileFailure, ProfileEntity?> getById(String id) {
    return TaskEither.tryCatch(
      () => _profileDataSource.getById(id).then((value) => value?.toEntity()),
      ProfileUnexpectedFailure.new,
    );
  }

  @override
  TaskEither<ProfileFailure, Unit> setAsActive(String id) {
    return TaskEither.tryCatch(() async {
      await _profileDataSource.edit(id, const ProfileEntriesCompanion(active: Value(true)));
      return unit;
    }, ProfileUnexpectedFailure.new);
  }

  @override
  TaskEither<ProfileFailure, Unit> setPinned(String id, bool pinned) {
    return TaskEither.tryCatch(() async {
      await _profileDataSource.edit(id, ProfileEntriesCompanion(pinned: Value(pinned)));
      return unit;
    }, ProfileUnexpectedFailure.new);
  }

  @override
  TaskEither<ProfileFailure, Unit> deleteById(String id, bool isActive) {
    return TaskEither.tryCatch(() async {
      await _profileDataSource.deleteById(id, isActive);
      await _profilePathResolver.file(id).delete();
      await _compatStore.dropOriginal(_profilePathResolver.file(id));
      return unit;
    }, ProfileUnexpectedFailure.new);
  }

  @override
  Stream<Either<ProfileFailure, ProfileEntity?>> watchActiveProfile() {
    return _profileDataSource.watchActiveProfile().map((event) => event?.toEntity()).handleExceptions((
      error,
      stackTrace,
    ) {
      loggy.error("error watching active profile", error, stackTrace);
      return ProfileUnexpectedFailure(error, stackTrace);
    });
  }

  @override
  Stream<Either<ProfileFailure, bool>> watchHasAnyProfile() {
    return _profileDataSource
        .watchProfilesCount()
        .map((event) => event != 0)
        .handleExceptions(ProfileUnexpectedFailure.new);
  }

  @override
  Stream<Either<ProfileFailure, List<ProfileEntity>>> watchAll({
    ProfilesSort sort = ProfilesSort.lastUpdate,
    SortMode sortMode = SortMode.ascending,
  }) {
    return _profileDataSource
        .watchAll(sort: sort, sortMode: sortMode)
        .map((event) => event.map((e) => e.toEntity()).toList())
        .handleExceptions(ProfileUnexpectedFailure.new);
  }

  @override
  TaskEither<ProfileFailure, Unit> upsertRemote(String url, {UserOverride? userOverride, CancelToken? cancelToken, bool force = false}) =>
      // 1.35.2 #2：地址解不开（系统密钥库打不开）时不去下载、不新建，提示重新导入；订阅本身不动
      museUrlUnreadable(url)
          ? TaskEither.left(const ProfileFailure.invalidUrl(museUnreadableHint))
          : TaskEither.tryCatch(
        () async => await _profileDataSource.getByUrl(url).then((profEntry) => profEntry?.toEntity()),
        ProfileFailure.unexpected,
      ).flatMap((profEntity) {
        // if profile is null, generate id
        final id = profEntity?.id ?? const Uuid().v4();
        final file = _profilePathResolver.file(id);
        final tempFile = _profilePathResolver.tempFile(id);
        try {
          if (profEntity != null && profEntity is RemoteProfileEntity) {
            // Update
            final existing = userOverride != null ? profEntity.copyWith(userOverride: userOverride) : profEntity;
            return _profileParser
                .updateRemote(rp: existing, tempFilePath: tempFile.path, cancelToken: cancelToken)
                .flatMap(
                  (profEntity) => _guardUpdate(file.path, tempFile.path, force: force).flatMap(
                    (_) =>
                        _keepOnFailure(
                          file.path,
                          validateConfig(
                            file.path,
                            tempFile.path,
                            ProfileParser.profileOverrideHelper(profile: profEntity),
                            false,
                          ),
                        ).flatMap(
                          (unit) => TaskEither.tryCatch(() async {
                            await _profileDataSource.edit(id, profEntity);
                            return unit;
                          }, ProfileFailure.unexpected),
                        ),
                  ),
                );
          } else {
            // Add
            return _profileParser
                .addRemote(
                  id: id,
                  url: url,
                  tempFilePath: tempFile.path,
                  userOverride: userOverride,
                  cancelToken: cancelToken,
                )
                .flatMap(
                  (profEntity) =>
                      validateConfig(
                        file.path,
                        tempFile.path,
                        ProfileParser.profileOverrideHelper(profile: profEntity),
                        false,
                      ).flatMap(
                        (unit) => TaskEither.tryCatch(() async {
                          await _profileDataSource.insert(profEntity);
                          return unit;
                        }, ProfileFailure.unexpected),
                      ),
                );
          }
        } finally {
          if (tempFile.existsSync()) tempFile.deleteSync();
        }
      });

  /// 1.14.0 R15: an empty answer, a web page, no nodes or a steep drop never reaches the core.
  TaskEither<ProfileFailure, Unit> _guardUpdate(String path, String tempPath, {required bool force}) => TaskEither(() async {
    try {
      final old = File(path);
      final oldBody = await old.exists() ? await old.readAsString() : '';
      final problem = museSubUpdateProblem(oldBody, await File(tempPath).readAsString(), force: force);
      if (problem != null) {
        loggy.warning('subscription update held back: $problem');
        return left(ProfileFailure.invalidConfig(problem));
      }
      return right(unit);
    } catch (e, st) {
      return left(ProfileFailure.unexpected(e, st));
    }
  });

  @override
  TaskEither<ProfileFailure, Unit> addLocal(String content, {UserOverride? userOverride}) =>
      TaskEither.tryCatch(() async {
        final id = const Uuid().v4();
        final file = _profilePathResolver.file(id);
        final tempFile = _profilePathResolver.tempFile(id);
        try {
          await tempFile.writeAsString(content);
          final task = _profileParser
              .addLocal(id: id, content: content, tempFilePath: tempFile.path, userOverride: userOverride)
              .flatMap(
                (profEntity) =>
                    validateConfig(
                      file.path,
                      tempFile.path,
                      ProfileParser.profileOverrideHelper(profile: profEntity),
                      false,
                    ).flatMap(
                      (unit) => TaskEither.tryCatch(() async {
                        await _profileDataSource.insert(profEntity);
                        return unit;
                      }, ProfileFailure.unexpected),
                    ),
              );
          return (await task.run()).getOrElse((l) => throw l);
        } finally {
          if (tempFile.existsSync()) tempFile.deleteSync();
        }
      }, ProfileFailure.unexpected);

  @override
  TaskEither<ProfileFailure, Unit> offlineUpdate(ProfileEntity profile, String nContent) =>
      TaskEither.tryCatch(
        () async => await _profileDataSource.getById(profile.id).then((profEntry) => profEntry?.toEntity()),
        ProfileFailure.unexpected,
      ).flatMap((oProfile) {
        if (oProfile == null || oProfile.runtimeType != profile.runtimeType) throw const ProfileFailure.notFound();
        if (profile.userOverride == null) loggy.warning('Updaing profile content with "userOverride" == null');
        final id = oProfile.id;
        final file = _profilePathResolver.file(id);
        final tempFile = _profilePathResolver.tempFile(id);
        try {
          return TaskEither.tryCatch(
            () async => await tempFile.writeAsString(nContent),
            ProfileFailure.unexpected,
          ).flatMap(
            (_) =>
                TaskEither.fromEither(
                  _profileParser.offlineUpdate(
                    profile: oProfile.copyWith(userOverride: profile.userOverride),
                    tempFilePath: tempFile.path,
                  ),
                ).flatMap(
                  (profEntity) =>
                      validateConfig(
                        file.path,
                        tempFile.path,
                        ProfileParser.profileOverrideHelper(profile: profEntity),
                        false,
                      ).flatMap(
                        (unit) => TaskEither.tryCatch(() async {
                          await _profileDataSource.edit(id, profEntity);
                          return unit;
                        }, ProfileFailure.unexpected),
                      ),
                ),
          );
        } finally {
          if (tempFile.existsSync()) tempFile.deleteSync();
        }
      });

  /// 1.14.0 R15: if saving the update fails part-way, the last good file is put back.
  TaskEither<ProfileFailure, Unit> _keepOnFailure(String path, TaskEither<ProfileFailure, Unit> save) => TaskEither(() async {
    final file = File(path);
    final backup = File('$path.prev');
    var kept = false;
    try {
      if (await file.exists()) {
        await file.copy(backup.path);
        kept = true;
      }
    } catch (_) {}
    final r = await save.run();
    try {
      if (kept) {
        if (r.isLeft()) {
          await backup.copy(path);
        }
        await backup.delete();
      }
    } catch (e) {
      loggy.warning('could not put the last good subscription back: $e');
    }
    return r;
  });

  @override
  TaskEither<ProfileFailure, Unit> validateConfig(String path, String tempPath, String? profileOverride, bool debug) {
    if (_compatSavesAsIs()) {
      // 兼容内核 (Android): kept exactly as downloaded when it reads that format natively
      return TaskEither<ProfileFailure, String>.tryCatch(
        () => File(tempPath).readAsString(),
        ProfileFailure.unexpected,
      ).flatMap((body) {
        if (!museCompatReadsNatively(body)) return _rescuedValidate(path, tempPath, profileOverride, debug);
        return TaskEither(() async {
          final problem = await _compatStore.saveAsIs(File(path), body);
          if (problem != null) return left(ProfileFailure.invalidConfig(problem));
          loggy.info("subscription saved as it came (compat core)");
          return right(unit);
        });
      });
    }
    return _rescuedValidate(path, tempPath, profileOverride, debug);
  }

  /// 穿云 1.35.1 需求 13（多级兜底）：内核拒收整理后的内容时，① 用原文再试；② 把节点分半重试，找出内核能用的
  /// 那部分（坏的记为「内核无法识别」跳过）；③ 一个也不行才报错，原因优先用整理时的中文说明。
  TaskEither<ProfileFailure, Unit> _rescuedValidate(String path, String tempPath, String? profileOverride, bool debug) => TaskEither(() async {
    final record = museRescueRecord(tempPath);
    try {
      final first = await _coreValidate(path, tempPath, profileOverride, debug).run();
      if (first.isRight()) return first;
      final temp = File(tempPath);
      final current = await temp.readAsString();
      if (record != null && record.original.trim().isNotEmpty && record.original != current) {
        await temp.writeAsString(record.original);
        final again = await _coreValidate(path, tempPath, profileOverride, debug).run();
        if (again.isRight()) return again;
      }
      final units = museImportUnits(current) ?? (record == null ? null : museImportUnits(record.original));
      if (units != null && units.units.isNotEmpty) {
        Future<bool> works(List<int> idx) async {
          await temp.writeAsString(units.build([for (final i in idx) units.units[i]]));
          return (await _coreValidate(path, tempPath, profileOverride, debug).run()).isRight();
        }

        final kept = await museKeepWorking(units.units.length, works);
        if (kept.isNotEmpty) {
          await temp.writeAsString(units.build([for (final i in kept) units.units[i]]));
          final last = await _coreValidate(path, tempPath, profileOverride, debug).run();
          if (last.isRight()) {
            museNoteCoreKept(units, kept);
            loggy.info('subscription imported in part: ${kept.length} of ${units.units.length} nodes');
            return last;
          }
        }
      }
      final reason = record?.result.error;
      return reason != null ? left(ProfileFailure.invalidConfig(reason)) : first;
    } finally {
      museForgetRescue(tempPath);
    }
  });

  /// The loaded core checks the body and saves the profile (标准内核: its conversion; 兼容内核 on
  /// Windows: the body as it came). A kept original is then older than the profile and dropped.
  TaskEither<ProfileFailure, Unit> _coreValidate(String path, String tempPath, String? profileOverride, bool debug) =>
      TaskEither.fromEither(_configOptionRepo.fullOptionsOverrided(profileOverride))
          .mapLeft((configOptionFailure) => ProfileFailure.invalidConfig(null, configOptionFailure))
          .flatMap(
            (overridedOptions) => _singbox
                .changeOptions(overridedOptions)
                .mapLeft(ProfileFailure.invalidConfig)
                .flatMap(
                  (_) => _singbox.validateConfigByPath(path, tempPath, debug).mapLeft(ProfileFailure.invalidConfig),
                ),
          )
          .flatMap(
            (_) => TaskEither.tryCatch(() async {
              await _compatStore.dropOriginal(File(path));
              return unit;
            }, ProfileFailure.unexpected),
          );

  @override
  TaskEither<ProfileFailure, String> generateConfig(String id) => TaskEither.fromEither(
    Either.tryCatch(() => _profilePathResolver.file(id), ProfileFailure.unexpected),
  ).flatMap((configFile) => _singbox.generateFullConfigByPath(configFile.path).mapLeft(ProfileFailure.unexpected));

  @override
  TaskEither<ProfileFailure, String> getRawConfig(String id) {
    return TaskEither.fromEither(
      Either.tryCatch(() => _profilePathResolver.file(id), ProfileFailure.unexpected),
    ).flatMap((configFile) => TaskEither.tryCatch(() => configFile.readAsString(), ProfileFailure.unexpected));
  }
}
