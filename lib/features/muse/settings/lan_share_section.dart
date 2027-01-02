// 穿云 1.45.0 ⑦ - 设置 › 网络 › 局域网共享：开关（默认关）、打开后列出本机局域网 IP 和端口（点一下复制），
// 以及做不到的事情。网卡只在这一块显示时读一次（打开设置页 / 打开开关），不轮询。逻辑见 logic/lan_share.dart。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/logic/lan_share.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 本机网卡地址（读一次；页面关掉即释放）。测试里覆盖。
final museLanNicsProvider = FutureProvider.autoDispose<List<MuseNicAddr>>((ref) async {
  final ifs = await NetworkInterface.list(includeLoopback: false, includeLinkLocal: false, type: InternetAddressType.IPv4);
  return [
    for (final i in ifs)
      for (final a in i.addresses) (i.name, a.address),
  ];
});

class MuseLanShareSection extends ConsumerWidget {
  const MuseLanShareSection({super.key, this.android, this.windows, this.macos});

  /// Platform overrides for tests; null = the running platform.
  final bool? android;
  final bool? windows;
  final bool? macos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(MusePrefs.lanShare);
    final mt = MuseTheme.of(context);
    final children = <Widget>[
      MuseSwitchTile(
        key: const ValueKey('lan_share'),
        leading: const Icon(Icons.lan_outlined),
        title: '局域网共享',
        subtitle: museLanShareSubtitle,
        value: on,
        onChanged: (v) => ref.read(MusePrefs.lanShare.notifier).update(v),
      ),
    ];
    if (on) {
      final port = museEffectiveMixedPort(ref.read);
      final running = ref.watch(serviceRunningProvider);
      final nics = ref.watch(museLanNicsProvider);
      final ips = museLanShareAddresses(nics.valueOrNull ?? const []);
      if (nics.hasValue && ips.isEmpty) {
        children.add(MuseTile(key: const ValueKey('lan_share_none'), leading: const Icon(Icons.wifi_off_outlined), title: museLanShareNoAddress));
      }
      for (final ip in ips)
        children.add(
          MuseTile(
            key: ValueKey('lan_share_ip_$ip'),
            leading: const Icon(Icons.computer_outlined),
            title: museLanShareEndpoint(ip, port),
            subtitle: 'IP $ip · 端口 $port · 点一下复制',
            trailing: const Icon(Icons.copy_outlined),
            onTap: () {
              Clipboard.setData(ClipboardData(text: museLanShareEndpoint(ip, port)));
              ref.read(inAppNotificationControllerProvider).showSuccessToast('已复制 ${museLanShareEndpoint(ip, port)}');
            },
          ),
        );
      if (!running) {
        children.add(MuseTile(key: const ValueKey('lan_share_not_running'), leading: const Icon(Icons.info_outlined), title: museLanShareNotRunning));
      }
    }
    final note = museLanSharePlatformNote(
      android: android ?? PlatformUtils.isAndroid,
      windows: windows ?? PlatformUtils.isWindows,
      macos: macos ?? PlatformUtils.isMacOS,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MuseSection(header: '局域网共享', dividerIndent: MuseSpace.s16, children: children),
        if (on)
          Padding(
            key: const ValueKey('lan_share_limits'),
            padding: EdgeInsets.symmetric(horizontal: MuseSpace.page(context), vertical: MuseSpace.s8),
            child: Text(
              [
                '做不到的事：',
                for (final l in museLanShareLimits) '· $l',
                if (note != null) '· $note',
              ].join('\n'),
              style: MuseType.caption(context).copyWith(color: mt.text2),
            ),
          ),
      ],
    );
  }
}
