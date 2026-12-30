// 穿云 1.39.0：飞行仪表台测试用的数据与装配（v1390_flight_test 用）。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/nodes/subs_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';

const _gb = 1024 * 1024 * 1024;

/// 四个订阅：正在用的（有流量与到期）、另一个机场、一个快到期的、一个本地配置。时间按现在算，结果固定。
/// 1.41.0：正在用的订阅到期日按日对齐（30 天后中午），「30 天后到期」不再随运行时刻在 29/30 之间变。
List<ProfileEntity> museFlightProfiles() {
  final now = DateTime.now();
  return [
    ProfileEntity.remote(
      id: 'p0',
      active: true,
      name: 'VPS主力',
      url: 'https://sub.example.com/p0',
      lastUpdate: now.subtract(const Duration(hours: 3, minutes: 5)),
      subInfo: SubscriptionInfo(upload: 2 * _gb, download: (30.4 * _gb).round(), total: 120 * _gb, expire: DateTime(now.year, now.month, now.day + 30, 12)),
    ),
    ProfileEntity.remote(
      id: 'p1',
      active: false,
      name: '备用机场',
      url: 'https://sub.example.com/p1',
      lastUpdate: now.subtract(const Duration(days: 2, hours: 1)),
      subInfo: SubscriptionInfo(upload: 0, download: 90 * _gb, total: 300 * _gb, expire: now.add(const Duration(days: 60, hours: 12))),
    ),
    ProfileEntity.remote(
      id: 'p2',
      active: false,
      name: '家宽 AI 一个名字很长很长的订阅',
      url: 'https://sub.example.com/p2',
      lastUpdate: now.subtract(const Duration(days: 9)),
      subInfo: SubscriptionInfo(upload: 0, download: (46.5 * _gb).round(), total: 50 * _gb, expire: now.add(const Duration(days: 2, hours: 12))),
    ),
    ProfileEntity.local(id: 'p3', active: false, name: '我的节点', lastUpdate: now.subtract(const Duration(days: 30))),
  ];
}

/// 订阅弹层的截图装配：节点页 + 遮罩 + 从下面升起的弹层（与 showMuseBottomSheet 的底色、圆角相同），整块在 type_shot 里。
class MuseFlightSubsShot extends StatelessWidget {
  const MuseFlightSubsShot({super.key});

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context);
    final h = MediaQuery.sizeOf(context).height;
    return Stack(
      children: [
        const MuseNodesPage(),
        const Positioned.fill(child: ColoredBox(color: Color(0x59000000))),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: h * 0.78,
          child: Material(
            color: f?.sheet ?? Theme.of(context).colorScheme.surface,
            shape: const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
            clipBehavior: Clip.antiAlias,
            child: const Padding(padding: EdgeInsets.only(top: 22), child: Align(alignment: Alignment.topCenter, child: MuseSubsPanel())),
          ),
        ),
      ],
    );
  }
}
