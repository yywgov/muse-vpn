import 'package:hiddify/features/muse/local_api/local_api_providers.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/net_tools.dart';
import 'package:hiddify/features/muse/logic/exit_race.dart' show museApplyExitCheckRule;
import 'package:hiddify/features/muse/logic/gemini_route.dart' show museApplyGeminiRule;
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/features/muse/logic/rule_set_update.dart';
import 'package:hiddify/features/muse/logic/quick_rules.dart';
import 'package:hiddify/features/muse/data/muse_health.dart';
import 'package:hiddify/features/muse/logic/compat_profile.dart' show museEffectiveCoreKind;
import 'package:hiddify/features/muse/logic/core_kind.dart';
import 'package:hiddify/features/muse/data/quick_rules_provider.dart';
import 'package:dartx/dartx.dart';
import 'package:fpdart/fpdart.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/model/optional_range.dart';
import 'package:hiddify/core/model/region.dart';
import 'package:hiddify/core/utils/exception_handler.dart';
import 'package:hiddify/core/utils/json_converters.dart';
import 'package:hiddify/core/utils/preferences_utils.dart';
import 'package:hiddify/features/log/model/log_level.dart';
import 'package:hiddify/features/muse/data/windows_admin.dart';
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/profile/data/profile_parser.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:hiddify/features/settings/model/config_option_failure.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/singbox/model/singbox_config_option.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract class ConfigOptions {
  static final serviceMode = PreferencesNotifier.create<ServiceMode, String>(
    "service-mode",
    ServiceMode.defaultMode,
    mapFrom: (value) => ServiceMode.choices.firstWhere((e) => e.key == value, orElse: () => ServiceMode.defaultMode),
    mapTo: (value) => value.key,
  );

  static final balancerStrategy = PreferencesNotifier.create<BalancerStrategy, String>(
    "balancer-strategy",
    BalancerStrategy.roundRobin,
    mapFrom: (value) => BalancerStrategy.values.firstWhere((e) => e.key == value),
    mapTo: (value) => value.key,
  );

  static final region = PreferencesNotifier.create<Region, String>(
    "region",
    Region.cn, // 穿云: fixed to mainland China -> CN sites/IPs go direct
    mapFrom: Region.values.byName,
    mapTo: (value) => value.name,
    overrideValue: Region.cn,
  );

  /// 穿云: global routing mode (规则 / 全局), applied on top of the route rules.
  static final museRouteMode = PreferencesNotifier.create<MuseRouteMode, String>(
    "muse-route-mode",
    MuseRouteMode.rule,
    mapFrom: MuseRouteMode.fromKey,
    mapTo: (value) => value.key,
  );

  static final useXrayCoreWhenPossible = PreferencesNotifier.create<bool, bool>("use-xray-core-when-possible", false);
  // static final blockAds = PreferencesNotifier.create<bool, bool>("block-ads", false);
  static final logLevel = PreferencesNotifier.create<LogLevel, String>(
    "log-level",
    LogLevel.warn,
    mapFrom: LogLevel.values.byName,
    mapTo: (value) => value.name,
  );

  static final resolveDestination = PreferencesNotifier.create<bool, bool>("resolve-destination", false);

  static final ipv6Mode = PreferencesNotifier.create<IPv6Mode, String>(
    "ipv6-mode",
    IPv6Mode.disable,
    mapFrom: (value) => IPv6Mode.values.firstWhere((e) => e.key == value),
    mapTo: (value) => value.key,
  );

  static final remoteDnsAddress = PreferencesNotifier.create<String, String>(
    "remote-dns-address",
    "tcp://8.8.8.8",
    possibleValues: List.of([
      "tcp://8.8.8.8",
      "tcp://8.8.4.4",
      "tcp://1.1.1.1",
      "tcp://9.9.9.9",
      "https://dns.google/dns-query",
      "https://1.1.1.1/dns-query",
      "https://dns.cloudflare.com/dns-query",
      "https://dns.quad9.net/dns-query",
      "https://doh.opendns.com/dns-query",
      "tls://8.8.8.8",
      "tls://1.1.1.1",
      "tls://dns.quad9.net",
      "local",
    ]),
    validator: (value) => value.isNotBlank,
  );

  static final remoteDnsDomainStrategy = PreferencesNotifier.create<DomainStrategy, String>(
    "remote-dns-domain-strategy",
    DomainStrategy.auto,
    mapFrom: (value) => DomainStrategy.values.firstWhere((e) => e.key == value),
    mapTo: (value) => value.key,
  );

  static final directDnsAddress = PreferencesNotifier.create<String, String>(
    "direct-dns-address",
    "udp://223.5.5.5", // 穿云: 1.1.1.1 is slow/unreliable from mainland China
    possibleValues: List.of([
      "udp://223.5.5.5",
      "udp://223.6.6.6",
      "udp://119.29.29.29",
      "udp://180.184.1.1",
      "udp://180.76.76.76",
      "udp://114.114.114.114",
      "https://dns.alidns.com/dns-query",
      "https://doh.pub/dns-query",
      "https://doh.360.cn/dns-query",
      "tls://dns.alidns.com",
      "tls://dot.pub",
      "local",
    ]),
    defaultValueFunction: (ref) => "udp://223.5.5.5",
    // 穿云: Cloudflare is slow / unreliable from mainland China, never use it for direct DNS
    validator: (value) => value.isNotBlank && !value.contains("1.1.1.1") && !value.contains("1.0.0.1"),
  );

  static final directDnsDomainStrategy = PreferencesNotifier.create<DomainStrategy, String>(
    "direct-dns-domain-strategy",
    DomainStrategy.auto,
    mapFrom: (value) => DomainStrategy.values.firstWhere((e) => e.key == value),
    mapTo: (value) => value.key,
  );

  static final mixedPort = PreferencesNotifier.create<int, int>(
    "mixed-port",
    12334,
    validator: (value) => isPort(value.toString()),
  );
  static final tproxyPort = PreferencesNotifier.create<int, int>(
    "tproxy-port",
    12335,
    validator: (value) => isPort(value.toString()),
  );
  static final redirectPort = PreferencesNotifier.create<int, int>(
    "redirect-port",
    12336,
    validator: (value) => isPort(value.toString()),
  );
  static final directPort = PreferencesNotifier.create<int, int>(
    "direct-port",
    12337,
    validator: (value) => isPort(value.toString()),
  );

  static final enableMixedPort = PreferencesNotifier.create<bool, bool>("enable-mixed-port", true);
  static final enableTproxyPort = PreferencesNotifier.create<bool, bool>("enable-tproxy-port", true);
  static final enableRedirectPort = PreferencesNotifier.create<bool, bool>("enable-redirect-port", true);
  static final enableDirectPort = PreferencesNotifier.create<bool, bool>("enable-direct-port", true);

  static final tunImplementation = PreferencesNotifier.create<TunImplementation, String>(
    "tun-implementation",
    TunImplementation.gvisor, // 穿云: mixed/system stack breaks traffic on Android (bind forwarder: operation not permitted)
    mapFrom: TunImplementation.values.byName,
    mapTo: (value) => value.name,
    // 标准内核 (sing-box) stays on gVisor; 兼容内核 (mihomo) gets mips when the config is built
    overrideValue: TunImplementation.gvisor,
  );

  static final mtu = PreferencesNotifier.create<int, int>("mtu", 9000);

  static final strictRoute = PreferencesNotifier.create<bool, bool>("strict-route", true);

  static final connectionTestUrl = PreferencesNotifier.create<String, String>(
    "connection-test-url",
    // 穿云 1.25.0：默认改走 HTTPS（两个内核都建议测速地址用 HTTPS）。明文 HTTP 的 204 可能被
    // 线路中途或服务端直接代答，测出的延迟比真实访问快、同一连接上的重复请求也可能失败；HTTPS 必须真的到达
    // 目标站。内核报的是同一连接上后几次往返的中位数（不含握手），所以多一次 TLS 握手只多花建连时间、不抬高读数。
    // 自己选过地址的用户不变。
    "https://www.gstatic.com/generate_204",
    possibleValues: List.of([
      "http://connectivitycheck.gstatic.com/generate_204",
      "http://www.gstatic.com/generate_204",
      "https://www.gstatic.com/generate_204",
      "https://redirector.googlevideo.com/generate_204",
      "http://cp.cloudflare.com",
      "http://kernel.org",
      "http://detectportal.firefox.com",
      "http://captive.apple.com/hotspot-detect.html",
      "https://1.1.1.1",
      "http://1.1.1.1",
    ]),
    validator: (value) => value.isNotBlank && isUrl(value),
  );

  static final urlTestInterval = PreferencesNotifier.create<Duration, int>(
    "url-test-interval",
    const Duration(minutes: 10),
    mapFrom: const IntervalInSecondsConverter().fromJson,
    mapTo: const IntervalInSecondsConverter().toJson,
  );

  static final enableClashApi = PreferencesNotifier.create<bool, bool>("enable-clash-api", true);

  static final clashApiPort = PreferencesNotifier.create<int, int>(
    "clash-api-port",
    16756,
    validator: (value) => isPort(value.toString()),
  );

  // static final bypassLan = PreferencesNotifier.create<bool, bool>("bypass-lan", false);

  static final allowConnectionFromLan = PreferencesNotifier.create<bool, bool>("allow-connection-from-lan", false);

  // 穿云 1.2.1: 「我的宽带」 (hysteria2-up-mbps / hysteria2-down-mbps) removed; the keys are
  // deleted on start-up by MuseRemovedFeaturesV121Migration.

  static final lanSharingPassword = PreferencesNotifier.create<String, String>("lan_sharing_password", "");

  static final enableFakeDns = PreferencesNotifier.create<bool, bool>("enable-fake-dns", false);

  // static final enableDnsRouting = PreferencesNotifier.create<bool, bool>("enable-dns-routing", true);

  static final independentDnsCache = PreferencesNotifier.create<bool, bool>("independent-dns-cache", true);

  static final enableTlsFragment = PreferencesNotifier.create<bool, bool>("enable-tls-fragment", false);

  static final fragmentPackets = PreferencesNotifier.create<String, String>(
    "fragment-packets",
    "tlshello",
    possibleValues: ["tlshello", "1-1", "1-2", "1-3", "1-4", "1-5"],
  );

  static final tlsFragmentSize = PreferencesNotifier.create<OptionalRange, String>(
    "tls-fragment-size",
    const OptionalRange(min: 10, max: 30),
    mapFrom: OptionalRange.parse,
    mapTo: const OptionalRangeJsonConverter().toJson,
  );

  static final tlsFragmentSleep = PreferencesNotifier.create<OptionalRange, String>(
    "tls-fragment-sleep",
    const OptionalRange(min: 2, max: 8),
    mapFrom: OptionalRange.parse,
    mapTo: const OptionalRangeJsonConverter().toJson,
  );

  static final enableTlsMixedSniCase = PreferencesNotifier.create<bool, bool>("enable-tls-mixed-sni-case", false);

  static final enableTlsPadding = PreferencesNotifier.create<bool, bool>("enable-tls-padding", false);

  static final tlsPaddingSize = PreferencesNotifier.create<OptionalRange, String>(
    "tls-padding-size",
    const OptionalRange(min: 1, max: 1500),
    mapFrom: OptionalRange.parse,
    mapTo: const OptionalRangeJsonConverter().toJson,
  );

  static final enableMux = PreferencesNotifier.create<bool, bool>("enable-mux", false);

  static final muxPadding = PreferencesNotifier.create<bool, bool>("mux-padding", false);

  static final muxMaxStreams = PreferencesNotifier.create<int, int>(
    "mux-max-streams",
    8,
    validator: (value) => value > 0,
  );

  static final muxProtocol = PreferencesNotifier.create<MuxProtocol, String>(
    "mux-protocol",
    MuxProtocol.h2mux,
    mapFrom: MuxProtocol.values.byName,
    mapTo: (value) => value.name,
  );

  static final chainStatus = PreferencesNotifier.create<ChainStatus, String>(
    "chain-status",
    ChainStatus.off,
    mapFrom: ChainStatus.values.byName,
    mapTo: (value) => value.name,
  );

  static final extraSecurityPsiphonRegion = PreferencesNotifier.create<PsiphonRegion, String>(
    "extra-security-psiphon-region",
    PsiphonRegion.auto,
    mapFrom: PsiphonRegion.values.byName,
    mapTo: (value) => value.name,
  );

  static final extraSecurityPsiphonConduitPairingId = PreferencesNotifier.create<String, String>(
    "extra-security-psiphon-conduit-pairing-id",
    "",
  );

  static final unblockerPsiphonRegion = PreferencesNotifier.create<PsiphonRegion, String>(
    "unblocker-psiphon-region",
    PsiphonRegion.auto,
    mapFrom: PsiphonRegion.values.byName,
    mapTo: (value) => value.name,
  );

  static final unblockerPsiphonConduitPairingId = PreferencesNotifier.create<String, String>(
    "unblocker-psiphon-conduit-pairing-id",
    "",
  );

  static final extraSecurityMode = PreferencesNotifier.create<ChainMode, String>(
    "extra-security-mode",
    ChainMode.warp,
    mapFrom: (value) => ChainMode.fromStored(value, ChainMode.warp),
    mapTo: (value) => value.name,
  );

  static final unblockerMode = PreferencesNotifier.create<ChainMode, String>(
    "unblocker-mode",
    ChainMode.psiphon,
    mapFrom: (value) => ChainMode.fromStored(value, ChainMode.psiphon),
    mapTo: (value) => value.name,
  );

  static final extraSecurityProfileId = PreferencesNotifier.create<String?, String?>(
    "extra-security-profile-id",
    null,
    mapFrom: (value) => value,
    mapTo: (value) => value,
  );
  static final unblockerProfileId = PreferencesNotifier.create<String?, String?>(
    "unblocker-profile-id",
    null,
    mapFrom: (value) => value,
    mapTo: (value) => value,
  );

  static final extraSecurityWarpLicenseKey = PreferencesNotifier.create<String, String>(
    "extra-security-warp-license-key",
    "",
  );

  static final unblockerWarpLicenseKey = PreferencesNotifier.create<String, String>("unblocker-warp-license-key", "");

  static final unblockerWarpCleanIp = PreferencesNotifier.create<String, String>("unblocker-warp-clean-ip", "auto");

  static final unblockerWarpPort = PreferencesNotifier.create<int, int>(
    "unblocker-warp-port",
    0,
    validator: (value) => isPort(value.toString()),
  );

  static final unblockerWarpNoise = PreferencesNotifier.create<OptionalRange, String>(
    "unblocker-warp-noise",
    const OptionalRange(min: 1, max: 3),
    mapFrom: (value) => OptionalRange.parse(value, allowEmpty: true),
    mapTo: const OptionalRangeJsonConverter().toJson,
  );

  static final unblockerWarpNoiseMode = PreferencesNotifier.create<String, String>("unblocker-warp-noise-mode", "m4");

  static final unblockerWarpNoiseDelay = PreferencesNotifier.create<OptionalRange, String>(
    "unblocker-warp-noise-delay",
    const OptionalRange(min: 10, max: 30),
    mapFrom: (value) => OptionalRange.parse(value, allowEmpty: true),
    mapTo: const OptionalRangeJsonConverter().toJson,
  );
  static final unblockerWarpNoiseSize = PreferencesNotifier.create<OptionalRange, String>(
    "unblocker-warp-noise-size",
    const OptionalRange(min: 10, max: 30),
    mapFrom: (value) => OptionalRange.parse(value, allowEmpty: true),
    mapTo: const OptionalRangeJsonConverter().toJson,
  );

  /// preferences to exclude from share and export
  static final privatePreferencesKeys = {
    "extra-security.warp.license-key",
    "unblocker.warp.license-key",
    "lan-sharing-password",
  };

  static final Map<String, StateNotifierProvider<PreferencesNotifier, dynamic>> preferences = {
    "balancer-strategy": balancerStrategy,
    // "block-ads": blockAds,
    "use-xray-core-when-possible": useXrayCoreWhenPossible,
    "service-mode": serviceMode,
    "log-level": logLevel,
    "resolve-destination": resolveDestination,
    "ipv6-mode": ipv6Mode,
    "remote-dns-address": remoteDnsAddress,
    "remote-dns-domain-strategy": remoteDnsDomainStrategy,
    "direct-dns-address": directDnsAddress,
    "direct-dns-domain-strategy": directDnsDomainStrategy,
    "mixed-port": mixedPort,
    "tproxy-port": tproxyPort,
    "direct-port": directPort,
    "redirect-port": redirectPort,
    "enable-mixed-port": enableMixedPort,
    "enable-tproxy-port": enableTproxyPort,
    "enable-direct-port": enableDirectPort,
    "enable-redirect-port": enableRedirectPort,
    "mtu": mtu,
    "strict-route": strictRoute,
    "connection-test-url": connectionTestUrl,
    "url-test-interval": urlTestInterval,
    "clash-api-port": clashApiPort,
    // "bypass-lan": bypassLan,
    "allow-connection-from-lan": allowConnectionFromLan,
    "lan-sharing-password": lanSharingPassword,
    // "enable-dns-routing": enableDnsRouting,

    // mux
    // "mux.enable": enableMux,
    // "mux.padding": muxPadding,
    // "mux.max-streams": muxMaxStreams,
    // "mux.protocol": muxProtocol,

    // tls-tricks
    "tls-tricks.enable-fragment": enableTlsFragment,
    "tls-tricks.fragment-packets": fragmentPackets,
    "tls-tricks.fragment-size": tlsFragmentSize,
    "tls-tricks.fragment-sleep": tlsFragmentSleep,
    "tls-tricks.mixed-sni-case": enableTlsMixedSniCase,
    "tls-tricks.enable-padding": enableTlsPadding,
    "tls-tricks.padding-size": tlsPaddingSize,

    // EXTRA-SECURITY
    // warp
    "extra-security.warp.license-key": extraSecurityWarpLicenseKey,
    // psiphon
    "extra-security.psiphon.region": extraSecurityPsiphonRegion,
    "extra-security.psiphon.conduit-pairing-id": extraSecurityPsiphonConduitPairingId,
    // profile
    "extra-security.profile.id": extraSecurityProfileId,

    // UNBLOCKER
    // warp
    "unblocker.warp.license-key": unblockerWarpLicenseKey,
    "unblocker.warp.clean-ip": unblockerWarpCleanIp,
    "unblocker.warp.clean-port": unblockerWarpPort,
    "unblocker.warp.noise": unblockerWarpNoise,
    "unblocker.warp.noise-size": unblockerWarpNoiseSize,
    "unblocker.warp.noise-mode": unblockerWarpNoiseMode,
    "unblocker.warp.noise-delay": unblockerWarpNoiseDelay,
    // psiphon
    "unblocker.psiphon.region": unblockerPsiphonRegion,
    "unblocker.psiphon.conduit-pairing-id": unblockerPsiphonConduitPairingId,
    // profile
    "unblocker.profile.id": unblockerProfileId,
  };


  static final singboxConfigOptions = Provider<SingboxConfigOption>((ref) {
    // final region = ref.watch(Preferences.region);
    // final rules = <SingboxRule>[];
    // final rules = switch (region) {
    //   Region.ir => [
    //       const SingboxRule(
    //         domains: "domain:.ir,geosite:ir",
    //         ip: "geoip:ir",
    //         outbound: RuleOutbound.bypass,
    //       ),
    //     ],
    //   Region.cn => [
    //       const SingboxRule(
    //         domains: "domain:.cn,geosite:cn",
    //         ip: "geoip:cn",
    //         outbound: RuleOutbound.bypass,
    //       ),
    //     ],
    //   Region.ru => [
    //       const SingboxRule(
    //         domains: "domain:.ru",
    //         ip: "geoip:ru",
    //         outbound: RuleOutbound.bypass,
    //       ),
    //     ],
    //   Region.af => [
    //       const SingboxRule(
    //         domains: "domain:.af,geosite:af",
    //         ip: "geoip:af",
    //         outbound: RuleOutbound.bypass,
    //       ),
    //     ],
    //   Region.id => [
    //       const SingboxRule(
    //         domains: "domain:.id,geosite:id",
    //         ip: "geoip:id",
    //         outbound: RuleOutbound.bypass,
    //       ),
    //     ],
    //   _ => <SingboxRule>[],
    // };

    // 穿云 1.0: the run-mode, LAN-sharing, DNS and test-interval screens are gone, so on
    // Android these are fixed to the values the app is built around (a value changed in an
    // older build must not keep the tunnel in a mode the user can no longer see).
    // 穿云 Windows: 系统代理 by default; TUN only while running as administrator (wintun),
    // otherwise it falls back to 系统代理 instead of failing to start.
    final android = PlatformUtils.isAndroid;
    // 穿云 1.41.0: 兼容内核 (mihomo) uses its mips TUN stack (upstream default; faster and does not
    // fail on Android's fd TUN like mixed); 标准内核 (sing-box) keeps gVisor.
    final coreKind = museEffectiveCoreKind(desktop: PlatformUtils.isDesktop, savedKey: ref.watch(MusePrefs.coreKind));
    final chosenMode = android ? ServiceMode.tun : ref.watch(serviceMode);
    final mode = (PlatformUtils.isWindows || PlatformUtils.isMacOS) && chosenMode == ServiceMode.tun && !WindowsAdmin.isElevated
        ? ServiceMode.systemProxy
        : chosenMode;
    // final reg = ref.watch(Preferences.region.notifier).raw();
    // 1.5.0: IPv6 (设置 › 高级); 关闭 keeps what the app did before
    final ipv6 = museIpv6Options(MuseIpv6Policy.fromKey(ref.watch(MusePrefs.ipv6Policy)));
    // 1.5.0: Fake-IP (设置 › 高级, off by default); it only changes anything in TUN mode
    final fakeIp = ref.watch(enableFakeDns);
    // 1.13.0 安全模式 (2 failed starts in a row): none of the user's own rules until they leave it
    final safe = ref.watch(museSafeModeProvider);
    return SingboxConfigOption(
      region: ref.watch(region).name,
      balancerStrategy: ref.watch(balancerStrategy),
      // blockAds: ref.watch(blockAds),
      useXrayCoreWhenPossible: ref.watch(useXrayCoreWhenPossible),
      executeConfigAsIs: false,
      logLevel: ref.watch(logLevel),
      resolveDestination: ref.watch(resolveDestination),
      ipv6Mode: ipv6?.mode ?? ref.watch(ipv6Mode),
      // 1.4.0: DNS preset (设置 › 网络); 默认 keeps the built-in address
      remoteDnsAddress: museDnsPreset(ref.watch(MusePrefs.dnsPreset)).address.isNotEmpty
          ? museDnsPreset(ref.watch(MusePrefs.dnsPreset)).address
          : ref.watch(remoteDnsAddress),
      remoteDnsDomainStrategy: ipv6?.strategy ?? ref.watch(remoteDnsDomainStrategy),
      directDnsAddress: 'udp://223.5.5.5', // 穿云: fixed on every platform
      directDnsDomainStrategy: ipv6?.strategy ?? ref.watch(directDnsDomainStrategy),
      mixedPort: ref.watch(mixedPort),
      tproxyPort: ref.watch(tproxyPort),
      directPort: ref.watch(directPort),
      redirectPort: ref.watch(redirectPort),
      enableMixedPort: ref.watch(enableMixedPort),
      enableTproxyPort: ref.watch(enableTproxyPort),
      enableDirectPort: ref.watch(enableDirectPort),
      enableRedirectPort: ref.watch(enableRedirectPort),
      tunImplementation: coreKind == MuseCoreKind.compat ? TunImplementation.mips : TunImplementation.gvisor,
      mtu: ref.watch(mtu),
      strictRoute: ref.watch(strictRoute),
      connectionTestUrl: ref.watch(connectionTestUrl),
      // re-test every 5 minutes while in use (the core stops testing when idle)
      urlTestInterval: const Duration(minutes: 5),
      enableClashApi: ref.watch(enableClashApi),
      clashApiPort: ref.watch(clashApiPort),
      // 1.6.0 C3 (#193): the per-install key of the local control API
      webSecret: ref.watch(museWebSecretProvider),
      enableTun: mode == ServiceMode.tun,
      // enableTunService: mode == false, //ServiceMode.tunService,
      setSystemProxy: mode == ServiceMode.systemProxy,
      // bypassLan: ref.watch(bypassLan),
      allowConnectionFromLan: false, // 穿云: loopback only on every platform (no LAN access to the proxy port)
      lanSharingPassword: ref.watch(lanSharingPassword),
      enableFakeDns: fakeIp,
      // enableDnsRouting: ref.watch(enableDnsRouting),
      independentDnsCache: ref.watch(independentDnsCache),
      // mux: SingboxMuxOption(
      //   enable: ref.watch(enableMux),
      //   padding: ref.watch(muxPadding),
      //   maxStreams: ref.watch(muxMaxStreams),
      //   protocol: ref.watch(muxProtocol),
      // ),
      tlsTricks: SingboxTlsTricks(
        enableFragment: ref.watch(enableTlsFragment),
        fragmentSize: ref.watch(tlsFragmentSize),
        fragmentSleep: ref.watch(tlsFragmentSleep),
        mixedSniCase: ref.watch(enableTlsMixedSniCase),
        enablePadding: ref.watch(enableTlsPadding),
        paddingSize: ref.watch(tlsPaddingSize),
      ),
      chainStatus: ChainStatus.off, // 穿云: no chain (WARP / Psiphon) proxies
      extraSecurity: SingboxExtraSecurityOption(
        mode: ref.watch(extraSecurityMode),
        warp: SingboxExtraSecurityWarpOption(licenseKey: ref.watch(extraSecurityWarpLicenseKey)),
        psiphon: SingboxExtraSecurityPsiphonOption(
          region: ref.watch(extraSecurityPsiphonRegion),
          conduitPairingId: ref.watch(extraSecurityPsiphonConduitPairingId),
        ),
        profile: SingboxExtraSecurityProfileOption(id: ref.watch(extraSecurityProfileId)),
      ),
      unblocker: SingboxUnblockerOption(
        mode: ref.watch(unblockerMode),
        warp: SingboxUnblockerWarpOption(
          licenseKey: ref.watch(unblockerWarpLicenseKey),
          cleanIp: ref.watch(unblockerWarpCleanIp),
          cleanPort: ref.watch(unblockerWarpPort),
          noise: ref.watch(unblockerWarpNoise),
          noiseMode: ref.watch(unblockerWarpNoiseMode),
          noiseSize: ref.watch(unblockerWarpNoiseSize),
          noiseDelay: ref.watch(unblockerWarpNoiseDelay),
        ),
        psiphon: SingboxUnblockerPsiphonOption(
          region: ref.watch(unblockerPsiphonRegion),
          conduitPairingId: ref.watch(unblockerPsiphonConduitPairingId),
        ),
        profile: SingboxUnblockerProfileOption(id: ref.watch(unblockerProfileId)),
      ),
      routeRule:
          RouteRule(
                // 1.5.0: 局域网 always first and on; Fake-IP exclusions right after it
                // 1.6.0 C3: 屏蔽此域名 (连接) right after 局域网
                // 1.35.2 #1：本机更新过的规则集地址带版本，内核换用新文件（museApplyRuleSetVersions）
                rules: museApplyRuleSetVersions(museApplyGeminiRule(museApplyExitCheckRule(museApplyBlockedHosts(museApplyQuickRules(museApplyBlockQuic(museApplyFakeIpExclusions(
                  musePinLanRule(
                    museApplyAdBlockLevel(
                  // 1.4.0: 分流 presets sit between the user's rules and the built-in ones
                  ref
                      .watch(museRouteMode)
                      .applyTo(
                        museApplyPresets(
                          safe ? const <Rule>[] : ref.watch(rulesNotifierProvider),
                          museParsePresetChoice(ref.watch(MusePrefs.rulePresets)),
                          // 1.4.1: rule-sets the user added by link
                          remote: safe ? const <MuseRemoteRuleSet>[] : museParseRemoteRuleSets(ref.watch(MusePrefs.remoteRuleSets)),
                        ),
                      ),
                  MuseAdBlockLevel.fromKey(ref.watch(Preferences.museAdBlockLevel)),
                    ),
                  ),
                  fakeIp: fakeIp,
                ), block: ref.watch(MusePrefs.blockQuic)),
                  // 1.12.0: 从连接加的规则（已保存的 + 仅本次）
                  safe ? const <MuseQuickRule>[] : [...museParseQuickRules(ref.watch(MusePrefs.quickRules)), ...ref.watch(museTempQuickRulesProvider)],
                ), safe ? const <String>[] : museParseBlockedHosts(ref.watch(MusePrefs.blockedHosts)))),
                  // 1.37.0：Gemini 专用分流（Google 全家固定走代理、屏蔽 Google 的 QUIC 与 IPv6 网段），排在出口检测之后
                  on: ref.watch(MusePrefs.geminiRoute),
                  android: PlatformUtils.isAndroid,
                  adDomains: MuseAdBlockLevel.fromKey(ref.watch(Preferences.museAdBlockLevel)) == MuseAdBlockLevel.off ? const [] : museGentleAdDomains,
                ),
                  MuseRuleSetUpdates.parse(ref.watch(MusePrefs.ruleSetUpdates)),
                  region: ref.watch(region).name,
                ),
              ).toProto3Json()!
              as Map<String, dynamic>,
    );
  });
}

class ConfigOptionRepository with ExceptionHandler, InfraLogger {
  ConfigOptionRepository({required this.preferences, required SingboxConfigOption Function() getConfigOptions})
    : _getConfigOptions = getConfigOptions;

  final SharedPreferences preferences;
  final SingboxConfigOption Function() _getConfigOptions;

  Either<ConfigOptionFailure, SingboxConfigOption> fullOptions() =>
      Either.tryCatch(() => _getConfigOptions(), ConfigOptionFailure.unexpected);

  Either<ConfigOptionFailure, SingboxConfigOption> fullOptionsOverrided(String? profileOverride) =>
      Either.tryCatch(() => _getConfigOptions(), ConfigOptionFailure.unexpected).flatMap(
        (options) => Either.tryCatch(() {
          final json = ProfileParser.applyProfileOverride(options.toJson(), profileOverride);
          return SingboxConfigOption.fromJson(json);
        }, ConfigOptionFailure.unexpected),
      );
}

/// 1.5.0 #7: what an IPv6 choice sets.
/// 1.20.1：关闭（默认）时远程 / 直连 DNS 策略为 ipv4_only（原来沿用 AsIS，仍会查 AAAA；系统代理模式下每个新境外域名
/// 首访多等一个经节点的往返）。sing-box 在 ipv4_only 下对 AAAA 直接回空，是标准行为。
({IPv6Mode mode, DomainStrategy strategy})? museIpv6Options(MuseIpv6Policy policy) => switch (policy) {
  MuseIpv6Policy.off => (mode: IPv6Mode.disable, strategy: DomainStrategy.ipv4Only),
  MuseIpv6Policy.preferV4 => (mode: IPv6Mode.enable, strategy: DomainStrategy.preferIpv4),
  MuseIpv6Policy.preferV6 => (mode: IPv6Mode.prefer, strategy: DomainStrategy.preferIpv6),
};
