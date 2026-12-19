import 'dart:async';
import 'dart:io';

import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/features/muse/desktop/mac_autostart.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auto_start_notifier.g.dart';

/// What 开机自启 starts 穿云 with (see museParseCliArgs).
const museAutostartArgs = ['--autostart'];

@Riverpod(keepAlive: true)
class AutoStartNotifier extends _$AutoStartNotifier with InfraLogger {
  Timer? _timer;

  @override
  Future<bool> build() async {
    if (!PlatformUtils.isDesktop) return false;
    // 1.36.0 (macOS)：登录项 plist（见 mac_autostart.dart）
    if (PlatformUtils.isMacOS) return MacAutostart.isEnabled();
    final appInfo = ref.watch(appInfoProvider).requireValue;
    // 穿云 1.6.0 C8: the start-up entry carries --autostart (开机自启时静默 tells it apart from a
    // start by hand). An entry written by an older version (no argument) is rewritten once.
    void setup(List<String> args) => launchAtStartup.setup(
      appName: appInfo.name,
      appPath: Platform.resolvedExecutable,
      packageName: "Chuanyun",
      args: args,
    );
    setup(museAutostartArgs);
    var isEnabled = await launchAtStartup.isEnabled();
    if (!isEnabled && Platform.isWindows) {
      try {
        setup(const []);
        final legacy = await launchAtStartup.isEnabled();
        setup(museAutostartArgs);
        if (legacy) {
          await launchAtStartup.enable();
          isEnabled = await launchAtStartup.isEnabled();
          loggy.info("auto start entry updated with $museAutostartArgs");
        }
      } catch (e) {
        setup(museAutostartArgs);
        loggy.warning("auto start entry update failed", e);
      }
    }
    loggy.info("auto start is [${isEnabled ? "Enabled" : "Disabled"}]");
    _startTimer();
    ref.onDispose(() => _timer?.cancel());
    return isEnabled;
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 15), (timer) => updateStatus());
  }

  Future<bool> updateStatus() async {
    loggy.debug("update auto start status");
    if (PlatformUtils.isMacOS) {
      final on = MacAutostart.isEnabled();
      state = AsyncValue.data(on);
      return on;
    }
    final isEnabled = await launchAtStartup.isEnabled();
    state = AsyncValue.data(isEnabled);
    return isEnabled;
  }

  Future<void> enable() async {
    loggy.debug("enabling auto start");
    if (PlatformUtils.isMacOS) {
      await MacAutostart.enable(museAutostartArgs);
      state = const AsyncValue.data(true);
      return;
    }
    await launchAtStartup.enable();
    state = const AsyncValue.data(true);
  }

  Future<void> disable() async {
    loggy.debug("disabling auto start");
    if (PlatformUtils.isMacOS) {
      await MacAutostart.disable();
      state = const AsyncValue.data(false);
      return;
    }
    await launchAtStartup.disable();
    state = const AsyncValue.data(false);
  }
}
