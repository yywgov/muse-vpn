import 'dart:convert';

import 'package:hiddify/utils/utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PreferencesMigration with InfraLogger {
  PreferencesMigration({required this.sharedPreferences});

  final SharedPreferences sharedPreferences;

  static const versionKey = "preferences_version";

  Future<void> migrate() async {
    final currentVersion = sharedPreferences.getInt(versionKey) ?? 0;

    final migrationSteps = <PreferencesMigrationStep>[
      PreferencesVersion1Migration(sharedPreferences),
      PreferencesVersion2Migration(sharedPreferences),
      MuseDefaultsV1Migration(sharedPreferences),
      MuseDefaultsV2Migration(sharedPreferences),
      MuseRemovedFeaturesV121Migration(sharedPreferences),
      MuseRemovedAdBlockV144Migration(sharedPreferences),
    ];

    if (currentVersion == migrationSteps.length) {
      loggy.debug("already using the latest version (v$currentVersion)");
      return;
    }

    final stopWatch = Stopwatch()..start();
    loggy.debug("migrating from v[$currentVersion] to v[${migrationSteps.length}]");
    for (int i = currentVersion; i < migrationSteps.length; i++) {
      loggy.debug("step [$i](v${i + 1})");
      await migrationSteps[i].migrate();
      await sharedPreferences.setInt(versionKey, i + 1);
    }
    stopWatch.stop();
    loggy.debug("migration took [${stopWatch.elapsedMilliseconds}]ms");
  }
}

abstract interface class PreferencesMigrationStep {
  PreferencesMigrationStep(this.sharedPreferences);

  final SharedPreferences sharedPreferences;

  Future<void> migrate();
}

class PreferencesVersion1Migration extends PreferencesMigrationStep with InfraLogger {
  PreferencesVersion1Migration(super.sharedPreferences);

  @override
  Future<void> migrate() async {
    if (sharedPreferences.getString("service-mode") case final String serviceMode) {
      final newMode = switch (serviceMode) {
        "proxy" || "system-proxy" || "vpn" => serviceMode,
        "systemProxy" => "system-proxy",
        "tun" => "vpn",
        _ => PlatformUtils.isDesktop ? "system-proxy" : "vpn",
      };
      loggy.debug("changing service-mode from [$serviceMode] to [$newMode]");
      await sharedPreferences.setString("service-mode", newMode);
    }

    if (sharedPreferences.getString("ipv6-mode") case final String ipv6Mode) {
      loggy.debug("changing ipv6-mode from [$ipv6Mode] to [${_ipv6Mapper(ipv6Mode)}]");
      await sharedPreferences.setString("ipv6-mode", _ipv6Mapper(ipv6Mode));
    }

    if (sharedPreferences.getString("remote-domain-dns-strategy") case final String remoteDomainStrategy) {
      loggy.debug(
        "changing [remote-domain-dns-strategy] = [$remoteDomainStrategy] to [remote-dns-domain-strategy] = [${_domainStrategyMapper(remoteDomainStrategy)}]",
      );
      await sharedPreferences.remove("remote-domain-dns-strategy");
      await sharedPreferences.setString("remote-dns-domain-strategy", _domainStrategyMapper(remoteDomainStrategy));
    }

    if (sharedPreferences.getString("direct-domain-dns-strategy") case final String directDomainStrategy) {
      loggy.debug(
        "changing [direct-domain-dns-strategy] = [$directDomainStrategy] to [direct-dns-domain-strategy] = [${_domainStrategyMapper(directDomainStrategy)}]",
      );
      await sharedPreferences.remove("direct-domain-dns-strategy");
      await sharedPreferences.setString("direct-dns-domain-strategy", _domainStrategyMapper(directDomainStrategy));
    }

    if (sharedPreferences.getInt("localDns-port") case final int directPort) {
      loggy.debug("changing [localDns-port] to [direct-port]");
      await sharedPreferences.remove("localDns-port");
      await sharedPreferences.setInt("direct-port", directPort);
    }

    await sharedPreferences.remove("execute-config-as-is");
    await sharedPreferences.remove("enable-tun");
    await sharedPreferences.remove("set-system-proxy");

    await sharedPreferences.remove("cron_profiles_update");
  }

  String _ipv6Mapper(String persisted) => switch (persisted) {
    "ipv4_only" || "prefer_ipv4" || "prefer_ipv4" || "ipv6_only" => persisted,
    "disable" => "ipv4_only",
    "enable" => "prefer_ipv4",
    "prefer" => "prefer_ipv6",
    "only" => "ipv6_only",
    _ => "ipv4_only",
  };

  String _domainStrategyMapper(String persisted) => switch (persisted) {
    "ipv4_only" || "prefer_ipv4" || "prefer_ipv4" || "ipv6_only" => persisted,
    "auto" => "",
    "preferIpv6" => "prefer_ipv6",
    "preferIpv4" => "prefer_ipv4",
    "ipv4Only" => "ipv4_only",
    "ipv6Only" => "ipv6_only",
    _ => "",
  };
}

/// App-based routing's switch gets its own key. Its mode used to be "off" while it was off, which is now taken as
/// never turned on.
class PreferencesVersion2Migration extends PreferencesMigrationStep with InfraLogger {
  PreferencesVersion2Migration(super.sharedPreferences);

  @override
  Future<void> migrate() async {
    if (sharedPreferences.getString("per_app_proxy_mode") case final String mode) {
      if (mode == "off") {
        loggy.debug("removing [per_app_proxy_mode] = [off]");
        await sharedPreferences.remove("per_app_proxy_mode");
      } else {
        loggy.debug("setting [per_app_proxy_enabled] for [per_app_proxy_mode] = [$mode]");
        await sharedPreferences.setBool("per_app_proxy_enabled", true);
      }
    }
  }
}


/// Muse VPN: one-time switch of existing installs to the faster China defaults
/// (CN direct routing, AliDNS for direct queries, mixed TUN stack).
class MuseDefaultsV1Migration extends PreferencesMigrationStep with InfraLogger {
  MuseDefaultsV1Migration(super.sharedPreferences);

  @override
  Future<void> migrate() async {
    loggy.debug("applying Muse VPN defaults v1");
    await sharedPreferences.setString("region", "cn");
    await sharedPreferences.setString("direct-dns-address", "udp://223.5.5.5");
    await sharedPreferences.setString("tun-implementation", "mixed");
  }
}

/// Muse VPN: revert TUN stack to gVisor. mixed/system connect but pass no
/// traffic on Android (hiddify-app#1179: "bind forwarder to interface: operation not permitted").
class MuseDefaultsV2Migration extends PreferencesMigrationStep with InfraLogger {
  MuseDefaultsV2Migration(super.sharedPreferences);

  @override
  Future<void> migrate() async {
    loggy.debug("applying Muse VPN defaults v2 (gvisor)");
    await sharedPreferences.setString("tun-implementation", "gvisor");
  }
}

/// 穿云 1.2.1: two features are gone. Their stored values must never act again after the update:
/// - 「按网络自动开关」 (trusted Wi-Fi auto disconnect / reconnect): enabled flag, trusted Wi-Fi
///   names and the "paused by 穿云" flag (the Android side also clears its copies and the
///   system network watcher at start-up, see Application.kt);
/// - 「我的宽带」 (Hysteria2 up/down Mbps from 1.2.0): Hysteria2 is automatic again.
class MuseRemovedFeaturesV121Migration extends PreferencesMigrationStep with InfraLogger {
  MuseRemovedFeaturesV121Migration(super.sharedPreferences);

  static const removedKeys = [
    "net_auto_enabled",
    "net_trusted_ssids",
    "net_auto_paused",
    "hysteria2-up-mbps",
    "hysteria2-down-mbps",
  ];

  @override
  Future<void> migrate() async {
    loggy.debug("removing the 1.2.0 按网络自动开关 / 我的宽带 preferences");
    for (final key in removedKeys) {
      await sharedPreferences.remove(key);
    }
  }
}

/// 穿云 1.44.0：「去广告」整项移除（用户要求）。升级后视为关闭、不留任何痕迹：
/// - 档位偏好 muse_ad_block_level 删掉（内置规则里的广告列表也已去掉，见 rules_notifier.dart）；
/// - 首页磁贴的顺序 / 隐藏名单里去掉 adblock；
/// - 场景里存的 ad_block 字段去掉。
class MuseRemovedAdBlockV144Migration extends PreferencesMigrationStep with InfraLogger {
  MuseRemovedAdBlockV144Migration(super.sharedPreferences);

  static const levelKey = "muse_ad_block_level";
  static const tileKeys = ["muse_home_tile_order", "muse_home_tiles_hidden"];
  static const scenesKey = "muse_scenes";

  /// 逗号列表里去掉 adblock。
  static String dropTile(String raw) => raw.split(',').where((e) => e.trim().isNotEmpty && e.trim() != 'adblock').join(',');

  /// 场景 JSON 里去掉 ad_block；读不懂的原样返回。
  static String dropSceneField(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! List) return raw;
      return jsonEncode([
        for (final e in j)
          if (e is Map) ({...e}..remove('ad_block')) else e,
      ]);
    } catch (_) {
      return raw;
    }
  }

  @override
  Future<void> migrate() async {
    loggy.debug("removing the ad-block preferences (1.44.0)");
    await sharedPreferences.remove(levelKey);
    for (final key in tileKeys) {
      final raw = sharedPreferences.getString(key);
      if (raw != null && raw.contains('adblock')) await sharedPreferences.setString(key, dropTile(raw));
    }
    final scenes = sharedPreferences.getString(scenesKey);
    if (scenes != null && scenes.contains('ad_block')) await sharedPreferences.setString(scenesKey, dropSceneField(scenes));
  }
}
