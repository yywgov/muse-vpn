// 穿云 1.35.0 - node list: 节点页顶部模式（手动选择 / 自动最快 / 负载均衡）与 ⋯ 菜单的选择弹窗。Split out of node_rows.dart / node_list.dart (same library, behaviour unchanged).
// Part of 穿云 (GPLv3).

part of 'node_list.dart';

/// 1.11.0 (A): one mode of the 节点 page's top bar — 手动选择, or a group of the main selector.
class MuseNodeMode {
  const MuseNodeMode({required this.key, required this.label, this.groupTag});

  /// 'manual' or the group's tag
  final String key;
  final String label;

  /// null = 手动选择
  final String? groupTag;
}

/// 1.11.0: the modes for the bar: 手动选择 first, then each group of [groups] (自动最快, 负载均衡, …).
/// Empty when there is no group to choose (the bar is hidden then).
/// 1.20.1：「自动最快」后面不再带延迟数字（用户觉得多余；节点卡片上已有各节点延迟）。[delayOf] 保留给调用方，不再用于文字。
List<MuseNodeMode> museNodeModes(List<OutboundInfo> groups, {required int Function(OutboundInfo) delayOf}) {
  if (groups.isEmpty) return const [];
  return [
    const MuseNodeMode(key: 'manual', label: '手动选择'),
    for (final g in groups)
      MuseNodeMode(
        key: g.tag,
        groupTag: g.tag,
        label: switch (museGroupIconKind(type: g.type, name: museNodeName(g).split(' → ').first.trim(), selectedDisplay: g.groupSelectedTagDisplay)) {
          MuseGroupIcon.autoFastest => '自动最快',
          MuseGroupIcon.loadBalance => '负载均衡',
          _ => museGroupName(museNodeName(g).split(' → ').first.trim()),
        },
      ),
  ];
}

/// 1.11.0: which mode the main group is in ([selected] = its pick).
String museNodeModeOf(List<MuseNodeMode> modes, String selected) =>
    modes.where((m) => m.groupTag != null && m.groupTag == selected).firstOrNull?.key ?? 'manual';

/// 1.11.0: the node 「手动选择」 switches to from a group: the most recent node still in the list,
/// else the fastest one that passed its test, else the first node; null when there is none.
String? museManualPick({required List<String> recent, required List<OutboundInfo> nodes, required int Function(OutboundInfo) delayOf}) {
  final present = {for (final n in nodes) n.tag};
  for (final r in recent) {
    if (present.contains(r)) return r;
  }
  final tested = [for (final n in nodes) if (museIsValidDelayMs(delayOf(n))) n]..sort((a, b) => delayOf(a).compareTo(delayOf(b)));
  return tested.firstOrNull?.tag ?? nodes.firstOrNull?.tag;
}

/// 1.11.0 (A): 手动选择 / 自动最快 / 负载均衡（1.20.1 起不带延迟数字）。
/// 1.23.0 P14 / P15：改用 [MuseSegmented]（同一种「抬起」式选中、可拖的滑块），不再用强调色实底。
class MuseNodeModeBar extends StatelessWidget {
  const MuseNodeModeBar({super.key, required this.modes, required this.selected, required this.onChanged});

  final List<MuseNodeMode> modes;
  final String selected;
  final ValueChanged<MuseNodeMode> onChanged;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: const ValueKey('node_mode_bar'),
    child: MuseSegmented<MuseNodeMode>(
      values: modes,
      selected: modes.where((m) => m.key == selected).firstOrNull ?? modes.first,
      label: (m) => m.label,
      onChanged: onChanged,
      height: MuseSize.nodeModeBar,
      large: true,
    ),
  );
}

/// 1.10.0: a choice from the ⋯ menu as a dialog (the current entries checked); null when dismissed.
/// Each option: (key, value, label, checked).
Future<T?> _museNodeChoice<T>(BuildContext context, String title, List<(String, T, String, bool)> options, {int? dividerAfter}) =>
    showMuseDialog<T>(
      context: context,
      builder: (c) => SimpleDialog(
        key: ValueKey('node_choice_$title'),
        title: Text(title),
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (dividerAfter != null && i == dividerAfter) const Divider(),
            ListTile(
              key: ValueKey(options[i].$1),
              title: Text(options[i].$3),
              trailing: options[i].$4 ? Icon(Icons.check_outlined, color: museBrandOf(c), size: MuseIconSize.small) : null,
              onTap: () => Navigator.of(c).pop(options[i].$2),
            ),
          ],
        ],
      ),
    );
