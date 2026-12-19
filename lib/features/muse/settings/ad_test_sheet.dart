// 穿云 1.37.0 - 设置 › 分流规则 ›「测试去广告」：点「开始测试」才发请求（logic/ad_test.dart），逐个检测几个已知的
// 广告域名是否被拦截、两个正常域名是否放行，结果用中文显示。不轮询。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/logic/ad_test.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 测试可替换：发请求的方式。
MuseAdConnect Function(int port) museAdProbeFactory = museAdHttpProbe;

Future<void> showMuseAdTestSheet(BuildContext context) => showMuseBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: MuseColors.card(context),
  builder: (_) => const MuseAdTestView(),
);

class MuseAdTestView extends ConsumerStatefulWidget {
  const MuseAdTestView({super.key});

  @override
  ConsumerState<MuseAdTestView> createState() => _AdTestState();
}

class _AdTestState extends ConsumerState<MuseAdTestView> {
  List<MuseAdTestRow>? _rows;
  var _busy = false;

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _rows = null;
    });
    final rows = ref.read(serviceRunningProvider) ? await museRunAdTest(museAdProbeFactory(museEffectiveMixedPort(ref.read))) : <MuseAdTestRow>[];
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    final connected = ref.watch(serviceRunningProvider);
    final level = MuseAdBlockLevel.fromKey(ref.watch(Preferences.museAdBlockLevel));
    final rows = _rows;
    final body = MuseTextLevel.body.style(context, color: mt.text1);
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          key: const ValueKey('ad_test_sheet'),
          padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('测试去广告', style: MuseTextLevel.title.style(context, color: mt.text1)),
              const SizedBox(height: MuseSpace.s8),
              Text('当前档位：${level.title}。${level.explain}', style: MuseTextLevel.secondary.style(context, color: mt.text2)),
              const SizedBox(height: MuseSpace.s12),
              if (rows != null) ...[
                Text(museAdTestSummary(rows, level: level.title, connected: connected), key: const ValueKey('ad_test_summary'), style: body.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: MuseSpace.s8),
                for (final r in rows)
                  Padding(
                    key: ValueKey('ad_test_row_${r.host}'),
                    padding: const EdgeInsets.symmetric(vertical: MuseSpace.s4),
                    child: Row(
                      children: [
                        Icon(
                          r.expected ? Icons.check_circle_outlined : Icons.error_outlined,
                          size: MuseIconSize.small,
                          color: r.expected ? MusePalette.green : MusePalette.orange,
                        ),
                        const SizedBox(width: MuseSpace.s8),
                        Expanded(
                          child: Text('${r.ad ? '广告' : '正常'} · ${r.host}', style: body.copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback)),
                        ),
                        Text(r.result.title, style: body),
                      ],
                    ),
                  ),
                const SizedBox(height: MuseSpace.s12),
              ],
              FilledButton(
                key: const ValueKey('ad_test_start'),
                onPressed: _busy ? null : _start,
                child: Text(_busy ? '正在测试' : (rows == null ? '开始测试' : '再测一次')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
