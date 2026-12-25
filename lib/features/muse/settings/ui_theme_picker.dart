// 穿云 1.39.0 外观 › 主题风格：经典（现有界面，默认）/ 飞行仪表台。两张现画的小预览并排，点一下即时生效
// （沿用配色切换的圆形揭开，只播一次），选择存在 muse_ui_theme，重开、升级后都保留；没存过的读作经典。
// 主题风格与配色（浅 / 深）互相独立：每个主题都有浅 / 深两版，预览按当前深浅画。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/settings/home_look_picker.dart' show MuseChoiceCard, MuseChoiceRow, MuseHomeLookPreview;
import 'package:hiddify/features/muse/widget/muse_theme_reveal.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 当前主题风格（读 muse_ui_theme；不认识的值读作经典）。
final museUiThemeProvider = Provider<MuseUiTheme>((ref) => MuseUiTheme.fromKey(ref.watch(MusePrefs.uiTheme)));

/// 写入主题风格。
Future<void> museApplyUiTheme(WidgetRef ref, MuseUiTheme theme) => ref.read(MusePrefs.uiTheme.notifier).update(theme.key);

/// 外观页「主题风格」：两张预览，点一下即时生效。
class MuseUiThemePicker extends ConsumerWidget {
  const MuseUiThemePicker({super.key});

  static const maxWidth = 132.0;
  static const aspect = 0.72;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(museUiThemeProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const ValueKey('appearance_ui_theme'),
      width: double.infinity,
      padding: const EdgeInsets.all(MuseSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MuseChoiceRow(
            maxWidth: maxWidth,
            children: [
              for (final t in MuseUiTheme.values)
                MuseChoiceCard(
                  tapKey: ValueKey('ui_theme_${t.key}'),
                  label: t.title,
                  semantics: '主题风格 ${t.title}',
                  selected: t == current,
                  aspect: aspect,
                  onTap: (at) {
                    if (t == current) return;
                    MuseThemeReveal.run(context, at, () => museApplyUiTheme(ref, t));
                  },
                  child: MuseUiThemePreview(theme: t, dark: dark),
                ),
            ],
          ),
          const SizedBox(height: MuseSpace.s8),
          Text(
            '主题风格和配色分开选：每个主题都有浅色、深色两版。',
            key: const ValueKey('ui_theme_hint'),
            style: MuseType.caption(context),
          ),
        ],
      ),
    );
  }
}

/// 一个主题风格的缩略图：经典 = 现有首页（细线）的缩影；飞行仪表台 = 舞台 + 半圆刻度 + 阅读面上的两行条目。
class MuseUiThemePreview extends StatelessWidget {
  const MuseUiThemePreview({super.key, required this.theme, required this.dark});

  final MuseUiTheme theme;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    if (theme == MuseUiTheme.flight) {
      return CustomPaint(painter: MuseFlightPreviewPainter(MuseFlight.forBrightness(dark ? Brightness.dark : Brightness.light)));
    }
    // 经典：按当前主题色与深浅现画（与「配色」预览同一种画法）
    final s = museSeededScheme(
      seed: MusePalette.seed,
      brightness: dark ? Brightness.dark : Brightness.light,
      style: MuseColorStyle.fromKey(MusePalette.colorStyle),
      pureBlack: dark,
    );
    // 经典首页（细线）的缩影，用经典配色画（飞行仪表台生效时也照经典的样子画）
    return Theme(
      data: Theme.of(context).copyWith(colorScheme: s),
      child: MuseHomeLookPreview(look: MuseHomeLook.of(MuseHomeLookKind.line)),
    );
  }
}

/// 飞行仪表台的缩略图（100 个单位宽）。
class MuseFlightPreviewPainter extends CustomPainter {
  MuseFlightPreviewPainter(this.f);

  final MuseFlight f;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 100;
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..shader = f.stage.createShader(rect));
    final line = Paint()
      ..color = f.hair
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, 0.6 * u);
    // 半圆刻度 + 值弧 + 亮点
    final c = Offset(50 * u, 46 * u);
    final r = 30 * u;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), math.pi, math.pi, false, line);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r - 4 * u),
      math.pi,
      math.pi * 0.3,
      false,
      Paint()
        ..color = f.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * u
        ..strokeCap = StrokeCap.round,
    );
    final a = math.pi * 1.3;
    final dot = c + Offset(math.cos(a), math.sin(a)) * (r - 4 * u);
    canvas.drawCircle(dot, 4 * u, Paint()..color = MuseFlight.ok.withValues(alpha: MuseFlightSize.dotGlow2Alpha));
    canvas.drawCircle(dot, 2.4 * u, Paint()..color = MuseFlight.ok);
    canvas.drawCircle(c, 11 * u, line..color = f.ink);
    // 阅读面 + 三行
    final top = 58 * u;
    final sheetR = Radius.circular(u * 9);
    final barR = Radius.circular(u * 2.5);
    final pillR = Radius.circular(u * 3.5);
    canvas.drawRRect(
      RRect.fromRectAndCorners(Rect.fromLTWH(0, top, size.width, size.height - top), topLeft: sheetR, topRight: sheetR),
      Paint()..color = f.sheet,
    );
    for (var i = 0; i < 3; i++) {
      final y = top + 14 * u + i * 16 * u;
      if (y + 6 * u > size.height) break;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(8 * u, y, 30 * u, 5 * u), barR), Paint()..color = f.ink.withValues(alpha: 0.85));
      final pill = i == 2 ? MuseFlight.alert : MuseFlight.ok;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(72 * u, y - 1 * u, 20 * u, 7 * u), pillR), Paint()..color = pill);
      canvas.drawLine(
        Offset(8 * u, y + 11 * u),
        Offset(92 * u, y + 11 * u),
        Paint()
          ..color = f.sheetHair
          ..strokeWidth = math.max(0.5, 0.4 * u),
      );
    }
  }

  @override
  bool shouldRepaint(MuseFlightPreviewPainter old) => old.f != f;
}
