import 'package:hiddify/features/muse/logic/import_rescue.dart';
import 'package:hiddify/features/muse/logic/compat_profile.dart';
import 'package:hiddify/features/muse/logic/sub_guard.dart';
import 'package:hiddify/features/muse/logic/sub_tools.dart';
import 'package:hiddify/features/muse/home/new_node_test.dart';
import 'package:hiddify/features/muse/home/first_fastest_dialog.dart' show museFastestToastAction;
import 'package:hiddify/features/muse/home/first_guide.dart' show museGuideAwaitConnectProvider;
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/router/dialog/dialog_notifier.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/data/profile_repository.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/model/profile_failure.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/utils/riverpod_utils.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_notifier.g.dart';

@riverpod
class AddProfileNotifier extends _$AddProfileNotifier with AppLogger {
  @override
  AsyncValue<Unit?> build() {
    ref.disposeDelay(const Duration(minutes: 1));
    ref.onDispose(() {
      loggy.debug("disposing");
      _cancelToken?.cancel();
    });
    listenSelf((previous, next) {
      final t = ref.read(translationsProvider).requireValue;
      final notification = ref.read(inAppNotificationControllerProvider);
      switch (next) {
        case AsyncData(value: final _?):
          // 穿云 1.35.1 需求 13：「已导入 N 个节点」/「已导入 N 个，跳过 M 个（原因）」
          final report = museLastImport;
          museLastImport = null;
          // 1.35.2 第二批 #5：没连接时提示条上直接给「测速并选最快」（新用户引导 / 空状态那条路会自己弹对话框，不重复）
          final offerFastest = !ref.read(serviceRunningProvider) && !ref.read(museGuideAwaitConnectProvider);
          notification.showSuccessToast(
            report == null || report.imported == 0 ? t.pages.profiles.msg.save.success : museImportSummary(report),
            action: offerFastest ? museFastestToastAction() : null,
          );
        case AsyncError(:final error):
          if (error case ProfileInvalidUrlFailure()) {
            notification.showErrorToast(t.pages.profiles.msg.invalidUrl);
          } else if (error case ProfileCancelByUserFailure()) {
            return;
          } else {
            ref
                .read(dialogNotifierProvider.notifier)
                .showCustomAlertFromErr(t.presentError(error, action: t.pages.profiles.msg.add.failure));
          }
      }
    });
    ref.onDispose(() {
      if (!(_cancelToken?.isCancelled ?? true)) _cancelToken?.cancel();
    });
    return const AsyncData(null);
  }

  ProfileRepository get _profilesRepo => ref.read(profileRepositoryProvider).requireValue;
  CancelToken? _cancelToken;

  // 穿云 1.5.0 #186
  void _warnPlainHttp(String url) {
    if (!museIsPlainHttpSub(url)) return;
    try {
      ref.read(inAppNotificationControllerProvider).showInfoToast(musePlainHttpWarning);
    } catch (_) {}
  }

  Future<void> addClipboard(String rawInput) async {
    if (state.isLoading) return;
    state = const AsyncLoading();
    museLastImport = null;
    state = await AsyncValue.guard(() async {
      // final activeProfile = await ref.read(activeProfileProvider.future);
      // final markAsActive = activeProfile == null || ref.read(Preferences.markNewProfileActive);
      final TaskEither<ProfileFailure, Unit> task;
      // 穿云 1.35.1 需求 13：先去掉 BOM / 零宽字符；整段只是一个订阅地址（前后可带一行说明）时当订阅链接
      final cleaned = museCleanImportText(rawInput);
      final subUrl = museImportUrl(cleaned);
      if (LinkParser.parse(cleaned) ?? (subUrl == null ? null : LinkParser.parse(subUrl)) case (final rs)?) {
        loggy.debug("adding profile, url: [${rs.url}]");
        _warnPlainHttp(rs.url);
        task = _profilesRepo.upsertRemote(
          rs.url,
          userOverride: rs.name.isNotEmpty ? UserOverride(name: rs.name) : null,
          cancelToken: _cancelToken = CancelToken(),
        );
      } else {
        loggy.debug("adding profile, content");
        // 内容（链接、Base64、通用订阅格式、JSON 配置）由 ProfileParser.addLocal 整理，Base64 也在那里解开
        task = _profilesRepo.addLocal(cleaned);
      }
      return await task
          .match(
            (err) {
              loggy.warning("failed to add profile", err);
              throw err;
            },
            (_) {
              loggy.info("successfully added profile");
              return unit;
            },
          )
          .run();
    });
  }

  Future<void> addManual({required String url, required UserOverride userOverride}) async {
    if (state.isLoading) return;
    state = const AsyncLoading();
    museLastImport = null;
    _warnPlainHttp(url);
    state = await AsyncValue.guard(() async {
      final task = _profilesRepo.upsertRemote(url, userOverride: userOverride);
      return await task
          .match(
            (err) {
              loggy.warning("failed to add profile", err);
              throw err;
            },
            (r) {
              loggy.info("successfully added profile, mark as active? [true]");
              return r;
            },
          )
          .run();
    });
  }
}

@riverpod
class UpdateProfileNotifier extends _$UpdateProfileNotifier with AppLogger {
  Timer? _resetTimer;

  @override
  AsyncValue<Unit?> build(String id) {
    ref.disposeDelay(const Duration(minutes: 1));
    ref.onDispose(() => _resetTimer?.cancel());
    return const AsyncData(null);
  }

  ProfileRepository get _profilesRepo => ref.read(profileRepositoryProvider).requireValue;

  Future<void> updateProfile(RemoteProfileEntity profile, {bool isBulk = false, bool force = false}) async {
    if (state.isLoading) return;
    _resetTimer?.cancel();
    state = const AsyncLoading();
    // 穿云 1.1: the config before the update; an unchanged subscription doesn't restart the tunnel
    final before = await _profilesRepo.getRawConfig(profile.id).getOrElse((_) => '').run();
    state = await AsyncValue.guard(() async {
      return await _profilesRepo
          .upsertRemote(profile.url, force: force)
          .match(
            (err) {
              loggy.warning("failed to update profile", err);
              throw err;
            },
            (_) async {
              loggy.info('successfully updated profile');

              await ref.read(activeProfileProvider.future).then((active) async {
                if (active != null && active.id == profile.id) {
                  final after = await _profilesRepo.getRawConfig(profile.id).getOrElse((_) => '').run();
                  if (before.isNotEmpty && before == after) {
                    loggy.info('subscription unchanged, keeping the running tunnel');
                    return;
                  }
                  await ref.read(connectionNotifierProvider.notifier).reconnect(profile);
                }
              });
              return unit;
            },
          )
          .run();
    });

    // Single, user-initiated updates report failure via a dialog; success is
    // shown inline by the button indicator. Bulk runs stay silent here and are
    // summarized in one aggregate toast by ForegroundProfilesUpdateNotifier.
    // 穿云 1.4.1: what the update changed (single, user-started updates)
    if (!isBulk && !state.hasError) {
      try {
        final after = await _profilesRepo.getRawConfig(profile.id).getOrElse((_) => '').run();
        final diff = museSubDiff(museProfileNodeNames(before), museProfileNodeNames(after));
        if (before.isNotEmpty && diff.changed) {
          ref.read(inAppNotificationControllerProvider).showInfoToast('${profile.name}：${diff.summary}');
        }
      } catch (_) {}
    }
    // 穿云 1.12.0: new nodes of the active subscription get one test (new_node_test.dart)
    if (!state.hasError) {
      try {
        final active = await ref.read(activeProfileProvider.future);
        if (active != null && active.id == profile.id && before.isNotEmpty) {
          final after = await _profilesRepo.getRawConfig(profile.id).getOrElse((_) => '').run();
          museNoteNewNodes(ref, museSubDiff(museProfileNodeNames(before), museProfileNodeNames(after)).added);
        }
      } catch (_) {}
    }
    // 1.14.0 R15: a steep drop in node count is held back; the user may still take it
    var retryForced = false;
    if (state case AsyncError(error: ProfileInvalidConfigFailure(:final message)) when !isBulk && !force && museSubIsDropMessage(message)) {
      retryForced = await ref
          .read(dialogNotifierProvider.notifier)
          .showConfirmation(title: '节点数骤减', message: '$message。\n\n如果确认订阅本来就变少了，可以仍然更新。', positiveBtnTxt: '仍然更新');
    } else if (state case AsyncError(:final error) when !isBulk) {
      final t = ref.read(translationsProvider).requireValue;
      ref
          .read(dialogNotifierProvider.notifier)
          .showCustomAlertFromErr(t.presentError(error, action: t.pages.profiles.msg.update.failure));
    }
    if (retryForced) {
      state = const AsyncData(null);
      return updateProfile(profile, force: true);
    }

    // Hold the success/failure result for 2s so the leading can flash an icon,
    // then reset to idle. Kept in the provider (not widget state) so it survives
    // the profile list re-sorting that happens right after an update.
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(seconds: 2), () => state = const AsyncData(null));
  }
}

@riverpod
class AddProfilePageNotifier extends _$AddProfilePageNotifier {
  @override
  AddProfilePages build() => AddProfilePages.options;

  void goOptions() => state = AddProfilePages.options;
  void goManual() => state = AddProfilePages.manual;
}

enum AddProfilePages { options, manual }
