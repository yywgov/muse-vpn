import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/theme/theme_extensions.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';

/// 穿云 1.2.1: status / navigation bar icons that contrast with the page: dark icons on the light
/// theme, light icons on the dark and true-black themes. Every app bar (AppBarTheme) and the app
/// root use it, so it follows a theme change at once and no page falls back to the AppBar's
/// guess from a transparent background (which picked white icons on the light theme).
SystemUiOverlayStyle museSystemOverlayStyle(Brightness themeBrightness) {
  final dark = themeBrightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark, // Android
    statusBarBrightness: dark ? Brightness.dark : Brightness.light, // iOS
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  );
}

/// 32 % black: dims the page behind a dialog / bottom sheet on the light theme.
/// 1.23.0 P24：浅色遮罩 0x52 → 0x33（约 20%），更轻不发灰
const museLightScrim = Color(0x33000000);

class AppTheme {
  AppTheme(this.mode, this.fontFamily, {this.blackWhenSystemDark = false, this.style = MuseThemeStyle.auto, this.fontFallback, this.ui = MuseUiTheme.classic});

  /// 1.39.0 外观 › 主题风格（经典 / 飞行仪表台），与深浅色独立
  final MuseUiTheme ui;

  /// 1.19.2: families tried after [fontFamily] glyph by glyph (Windows: the bundled Emoji face for
  /// flags, which the system font draws as letters)
  final List<String>? fontFallback;

  /// 1.19.0 P5 外观 › 主题（默认 = 按深浅色）
  final MuseThemeStyle style;

  /// 1.19.0 P5: MaterialApp 的 themeMode（固定深浅的主题优先于深浅色设置）
  ThemeMode get themeMode => style.forcedMode ?? mode.flutterThemeMode;

  /// 1.16.0 B9: 跟随系统 + 纯黑 (系统切到深色时用纯黑背景)
  final bool blackWhenSystemDark;

  static Color get brand => MusePalette.brand;

  /// 1.6.2: the accent colour itself (主题色), the scheme's seed
  static Color get seed => MusePalette.seed;

  // smooth on 120 Hz phones: the predictive-back aware Android transition
  static const _transitions = PageTransitionsTheme(builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()});
  final AppThemeMode mode;
  final String fontFamily;

  /// 1.6.1: the Material 3 colour scheme seeded by 主题色 in the chosen 配色风格 (纯黑 lowers the
  /// dark surfaces). Material You wallpaper colours are ignored on purpose.
  ColorScheme scheme(Brightness brightness) {
    // 1.39.0：飞行仪表台用自带的浅 / 深配色（主题色、纯黑不参与）
    if (ui == MuseUiTheme.flight) return museFlightScheme(brightness);
    return museSeededScheme(
      seed: seed,
      brightness: brightness,
      style: MuseColorStyle.fromKey(MusePalette.colorStyle),
      pureBlack:
          style == MuseThemeStyle.black ||
          (style == MuseThemeStyle.auto && museUsePureBlack(mode, blackWhenSystemDark: blackWhenSystemDark, brightness: brightness)),
    );
  }

  ThemeData lightTheme(ColorScheme? lightColorScheme) => _cached(scheme(Brightness.light));

  ThemeData darkTheme(ColorScheme? darkColorScheme) => _cached(scheme(Brightness.dark));

  /// 1.6.1: ThemeData is built once per (colour scheme, font) and reused, so rebuilding the app
  /// (or switching back to a style used before) does not rebuild the theme. The schemes
  /// themselves are cached by museSeededScheme; the few combinations (seeds × styles ×
  /// brightness × 纯黑) keep this small.
  static final _themes = <(ColorScheme, String, String?, MuseUiTheme), ThemeData>{};

  /// How many ThemeData were actually built (tests).
  static int debugThemeBuilds = 0;

  ThemeData _cached(ColorScheme s) => _themes.putIfAbsent((s, fontFamily, fontFallback?.join(','), ui), () {
    debugThemeBuilds++;
    final t = _theme(s);
    // 1.37.0 排版：主题里所有字样式的数字都用等宽字形（延迟、网速、时长跳动时不左右晃）
    // 1.40.0 全局去小字：Material 自带的小字阶（bodySmall 12 / labelMedium 12 / labelSmall 11——输入框说明、tooltip、
    // 徽标、底栏等默认用它们）都抬到 14
    return t.copyWith(
      textTheme: museMinTextTheme(museTabularTextTheme(t.textTheme)),
      primaryTextTheme: museMinTextTheme(museTabularTextTheme(t.primaryTextTheme)),
    );
  });

  ThemeData _theme(ColorScheme s) {
    final dark = s.brightness == Brightness.dark;
    final page = MuseSurface.page.color(s);
    final card = MuseSurface.card.color(s);
    // dialogs and sheets sit one level above the page (dark: one more, so they lift off it)
    final floating = dark ? MuseSurface.block.color(s) : card;
    return ThemeData(
      useMaterial3: true,
      colorScheme: s,
      scaffoldBackgroundColor: page,
      canvasColor: page,
      // 1.19.1 A10: one hover / focus tint for every ink surface (rows, buttons, cards) — visible on
      // the desktop, where the default was too faint to notice
      hoverColor: s.onSurface.withValues(alpha: MuseDesk.themeHoverAlpha),
      focusColor: s.primary.withValues(alpha: MuseDesk.themeFocusAlpha),
      // 1.23.0 N19：按下的反馈——前景 8% 高亮 + 便宜克制的普通水波（不用着色器水波 InkSparkle）
      highlightColor: s.onSurface.withValues(alpha: MusePress.highlightAlpha),
      splashFactory: InkRipple.splashFactory,
      appBarTheme: AppBarTheme(
        systemOverlayStyle: museSystemOverlayStyle(s.brightness),
        backgroundColor: page,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        foregroundColor: s.onSurface,
      ),
      // 1.21.0 V5：文字按钮 / 链接用主题色的文字色调（≥ 4.5:1），填充仍是主题色原值
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: s.accentText)),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        shape: RoundedSuperellipseBorder(borderRadius: MuseRadius.cardAll),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: s.onSurfaceVariant,
        minTileHeight: MuseSize.rowMin,
        contentPadding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16),
        // 1.23.0 P4：列表行引用字阶令牌（主文字 body 16/24、副文字 footnote 13/18），不再写字面量
        titleTextStyle: _level(MuseTextLevel.body, s.onSurface),
        subtitleTextStyle: _level(MuseTextLevel.footnote, s.onSurfaceVariant),
      ),
      // 1.22.0 第 2 段：按住开关时拇指鼓起（Material 自带按下变大）并变成透明玻璃，透出下面的轨道；松开回原样
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.pressed) && !st.contains(WidgetState.disabled)
              ? museGlassThumb(dark)
              : st.contains(WidgetState.selected)
              ? museSwitchThumbOn(s.primary, s.onPrimary)
              : s.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? s.primary : s.surfaceContainerHighest),
        trackOutlineColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? Colors.transparent : s.outline),
      ),
      // 1.22.0 第 2 段：按住滑块时拇指鼓成透明玻璃（见 MuseGlassSliderThumb）
      sliderTheme: SliderThemeData(thumbShape: MuseGlassSliderThumb(dark: dark)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: MuseShape.full)),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(selectedBackgroundColor: s.secondaryContainer, selectedForegroundColor: s.onSecondaryContainer),
      ),
      chipTheme: ChipThemeData(
        shape: MuseShape.sm,
        selectedColor: s.secondaryContainer,
        side: BorderSide(color: s.outlineVariant),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: s.primaryContainer,
        foregroundColor: s.onPrimaryContainer,
        elevation: 0,
        shape: MuseShape.lg,
      ),
      // 1.2.1: a lighter scrim behind dialogs and bottom sheets, so the dark status bar icons
      // stay readable on the light theme while one is open (the default black54 hid them)
      dialogTheme: DialogThemeData(
        barrierColor: dark ? null : museLightScrim,
        backgroundColor: floating,
        surfaceTintColor: Colors.transparent,
        // 1.35.0：浮起层级用 MuseRelief 令牌（设计规格 §1.3 float）
        elevation: MuseRelief.floatElevation,
        shadowColor: MuseRelief.floatShadowColor(dark),
        shape: MuseShape.xxl,
        // 1.23.0 P24：弹窗标题 20/26、字重 600（中文只用 400 / 600）
        titleTextStyle: TextStyle(fontFamily: _family, fontFamilyFallback: fontFallback, fontSize: MuseDialogType.titleSize, height: MuseDialogType.titleHeight / MuseDialogType.titleSize, fontWeight: FontWeight.w600, leadingDistribution: TextLeadingDistribution.even, color: s.onSurface),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        modalBarrierColor: dark ? null : museLightScrim,
        backgroundColor: floating,
        surfaceTintColor: Colors.transparent,
        elevation: MuseRelief.floatElevation,
        modalElevation: MuseRelief.floatElevation,
        shadowColor: MuseRelief.floatShadowColor(dark),
      ),
      // 1.40.0 全局去小字：tooltip 在电脑上默认 12 号，统一 14（颜色与 Material 默认相同：浅色白字、深色黑字）
      tooltipTheme: TooltipThemeData(textStyle: _level(MuseTextLevel.footnote, dark ? Colors.black : Colors.white)),
      popupMenuTheme: PopupMenuThemeData(color: floating, surfaceTintColor: Colors.transparent, shape: MuseShape.md, elevation: MuseRelief.floatElevation, shadowColor: MuseRelief.floatShadowColor(dark)),
      navigationBarTheme: _navBar(s),
      navigationRailTheme: _rail(s),
      dividerTheme: DividerThemeData(color: s.outlineVariant, thickness: MuseSize.hairline, space: MuseSize.hairline),
      fontFamily: _family,
      fontFamilyFallback: fontFallback,
      pageTransitionsTheme: _transitions,
      // 1.39.0：飞行仪表台的令牌挂在主题上，页面按有无它换样式（经典主题没有它，界面不变）
      extensions: <ThemeExtension<dynamic>>{ConnectionButtonTheme.light, if (ui == MuseUiTheme.flight) MuseFlight.forBrightness(s.brightness)},
    );
  }

  String? get _family => fontFamily.isEmpty ? null : fontFamily;

  /// 1.6.1 bottom nav (Material 3): icon + label, the selected icon sits in a tonal pill.
  NavigationBarThemeData _navBar(ColorScheme s) => NavigationBarThemeData(
    height: MuseSize.navBarHeight,
    elevation: 0,
    backgroundColor: MuseSurface.card.color(s),
    surfaceTintColor: Colors.transparent,
    indicatorColor: s.secondaryContainer,
    indicatorShape: MuseShape.full,
    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    iconTheme: WidgetStateProperty.resolveWith(
      (st) => IconThemeData(size: MuseIconSize.regular, color: st.contains(WidgetState.selected) ? s.onSecondaryContainer : s.onSurfaceVariant),
    ),
    labelTextStyle: WidgetStateProperty.resolveWith(
      // 1.23.0 P4 / P6：底栏中文标签 12 → footnote 13，中文只用 400 / 600
      (st) => _level(
        MuseTextLevel.footnote,
        st.contains(WidgetState.selected) ? s.onSurface : s.onSurfaceVariant,
        weight: st.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w400,
      ),
    ),
  );

  /// 1.23.0 P4：主题里的文字样式也取自 [MuseTextLevel]（字号 / 行高 / 字重），字体沿用主题字体。
  TextStyle _level(MuseTextLevel l, Color color, {FontWeight? weight}) => TextStyle(
    fontFamily: _family,
    fontFamilyFallback: fontFallback,
    fontSize: l.size,
    height: l.lineHeight / l.size,
    fontWeight: weight ?? l.weight,
    leadingDistribution: TextLeadingDistribution.even,
    color: color,
    fontFeatures: MuseType.tabular,
  );

  NavigationRailThemeData _rail(ColorScheme s) => NavigationRailThemeData(
    backgroundColor: Colors.transparent,
    indicatorColor: s.secondaryContainer,
    indicatorShape: MuseShape.full,
    selectedIconTheme: IconThemeData(size: MuseIconSize.regular, color: s.onSecondaryContainer),
    unselectedIconTheme: IconThemeData(size: MuseIconSize.regular, color: s.onSurfaceVariant),
    selectedLabelTextStyle: _level(MuseTextLevel.footnote, s.onSurface, weight: FontWeight.w600),
    unselectedLabelTextStyle: _level(MuseTextLevel.footnote, s.onSurfaceVariant),
  );

  CupertinoThemeData cupertinoThemeData(bool sysDark, ColorScheme? lightColorScheme, ColorScheme? darkColorScheme) {
    final bool isDark = switch (mode) {
      AppThemeMode.system => sysDark,
      AppThemeMode.light => false,
      AppThemeMode.dark => true,
      AppThemeMode.black => true,
    };
    final def = CupertinoThemeData(brightness: isDark ? Brightness.dark : Brightness.light);
    // final def = CupertinoThemeData(brightness: Brightness.dark);

    // return def;
    final defaultMaterialTheme = isDark ? darkTheme(darkColorScheme) : lightTheme(lightColorScheme);
    return MaterialBasedCupertinoThemeData(
      materialTheme: defaultMaterialTheme.copyWith(
        cupertinoOverrideTheme: def.copyWith(
          textTheme: CupertinoTextThemeData(
            textStyle: def.textTheme.textStyle.copyWith(fontFamily: fontFamily),
            actionTextStyle: def.textTheme.actionTextStyle.copyWith(fontFamily: fontFamily),
            navActionTextStyle: def.textTheme.navActionTextStyle.copyWith(fontFamily: fontFamily),
            navTitleTextStyle: def.textTheme.navTitleTextStyle.copyWith(fontFamily: fontFamily),
            navLargeTitleTextStyle: def.textTheme.navLargeTitleTextStyle.copyWith(fontFamily: fontFamily),
            pickerTextStyle: def.textTheme.pickerTextStyle.copyWith(fontFamily: fontFamily),
            dateTimePickerTextStyle: def.textTheme.dateTimePickerTextStyle.copyWith(fontFamily: fontFamily),
            tabLabelTextStyle: def.textTheme.tabLabelTextStyle.copyWith(fontFamily: fontFamily),
          ).copyWith(),
          barBackgroundColor: def.barBackgroundColor,
          scaffoldBackgroundColor: def.scaffoldBackgroundColor,
        ),
      ),
    );
  }
}

/// 1.16.0 B9: whether the dark scheme is pure black: 深色 + 纯黑, or 跟随系统 + 纯黑 while the
/// system is dark. 浅色 is never black.
bool museUsePureBlack(AppThemeMode mode, {required bool blackWhenSystemDark, required Brightness brightness}) =>
    brightness == Brightness.dark && (mode.trueBlack || (mode == AppThemeMode.system && blackWhenSystemDark));

/// 1.37.0 排版：给一套字样式都加上等宽数字（tabularFigures）。
TextTheme museTabularTextTheme(TextTheme t) {
  TextStyle? f(TextStyle? s) => s?.copyWith(fontFeatures: [...?s.fontFeatures?.where((e) => e.feature != 'tnum'), ...MuseType.tabular]);
  return t.copyWith(
    displayLarge: f(t.displayLarge),
    displayMedium: f(t.displayMedium),
    displaySmall: f(t.displaySmall),
    headlineLarge: f(t.headlineLarge),
    headlineMedium: f(t.headlineMedium),
    headlineSmall: f(t.headlineSmall),
    titleLarge: f(t.titleLarge),
    titleMedium: f(t.titleMedium),
    titleSmall: f(t.titleSmall),
    bodyLarge: f(t.bodyLarge),
    bodyMedium: f(t.bodyMedium),
    bodySmall: f(t.bodySmall),
    labelLarge: f(t.labelLarge),
    labelMedium: f(t.labelMedium),
    labelSmall: f(t.labelSmall),
  );
}

/// 1.40.0 全局去小字：字号小于 [MuseTextLevel.min]（14）的字样式抬到 14，行高不低于 20（与 footnote 同）。
/// 主题里的字样式多半没写字号，用的是 Material 字阶几何（Typography 2021：bodySmall 12、labelMedium 12、
/// labelSmall 11，英文 / 中文 / 高字三套里取最小）；这里把实际会生效的字号算出来，小于 14 的显式写成 14。
TextTheme museMinTextTheme(TextTheme t) {
  final geos = [Typography.englishLike2021, Typography.dense2021, Typography.tall2021];
  TextStyle? f(TextStyle? s, TextStyle? Function(TextTheme g) pick) {
    if (s == null) return s;
    final sizes = [for (final g in geos) s.fontSize ?? pick(g)?.fontSize ?? MuseTextLevel.min];
    final size = sizes.reduce((a, b) => a < b ? a : b);
    if (size >= MuseTextLevel.min) return s;
    const min = MuseTextLevel.min;
    final h = s.height ?? pick(geos.first)?.height;
    final line = h == null ? MuseTextLevel.footnote.lineHeight : (h * size).clamp(MuseTextLevel.footnote.lineHeight, 99.0);
    return s.copyWith(fontSize: min, height: line / min);
  }

  return t.copyWith(
    displayLarge: f(t.displayLarge, (g) => g.displayLarge),
    displayMedium: f(t.displayMedium, (g) => g.displayMedium),
    displaySmall: f(t.displaySmall, (g) => g.displaySmall),
    headlineLarge: f(t.headlineLarge, (g) => g.headlineLarge),
    headlineMedium: f(t.headlineMedium, (g) => g.headlineMedium),
    headlineSmall: f(t.headlineSmall, (g) => g.headlineSmall),
    titleLarge: f(t.titleLarge, (g) => g.titleLarge),
    titleMedium: f(t.titleMedium, (g) => g.titleMedium),
    titleSmall: f(t.titleSmall, (g) => g.titleSmall),
    bodyLarge: f(t.bodyLarge, (g) => g.bodyLarge),
    bodyMedium: f(t.bodyMedium, (g) => g.bodyMedium),
    bodySmall: f(t.bodySmall, (g) => g.bodySmall),
    labelLarge: f(t.labelLarge, (g) => g.labelLarge),
    labelMedium: f(t.labelMedium, (g) => g.labelMedium),
    labelSmall: f(t.labelSmall, (g) => g.labelSmall),
  );
}
