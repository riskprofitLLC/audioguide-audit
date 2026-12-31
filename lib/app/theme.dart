import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';

import 'design_tokens.dart';
import 'app_palette.dart';

export 'design_tokens.dart';
export 'app_palette.dart';

/// Тема приложения.
///
/// `flex_color_scheme` остаётся базой для консистентности M3,
/// но поверх — ручные оверряды аудиогида. Шрифты «Маркировки»:
/// Unbounded (дисплей), Onest (текст), JetBrains Mono (метки).
///
/// Светлая и тёмная темы собираются ОДНИМ билдером [build] из
/// ролевого набора [AppPalette]: светлая — «Маркировка», тёмная —
/// «ночная стоянка». Тему пользователь выбирает в настройках
/// (по умолчанию — светлая).
/// Кегль подписей ряда капсулы навигации (требование владельца —
/// компактнее штатного labelSmall): пять пунктов укладываются в
/// ячейку без обрезки на узких экранах.
const double _kCapsuleLabelFontSize =
    10;

class AppTheme {
  AppTheme._();

  /// Анимация показа/скрытия нижних панелей (шторок) — плавное
  /// выезжание вместо резкого дефолтного.
  static const AnimationStyle sheetAnimationStyle = AnimationStyle(
    duration: Duration(milliseconds: 300),
    reverseDuration: Duration(milliseconds: 260),
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Светлая тема — «Маркировка».
  ///
  /// Кешируется (Б15, замечание Sonnet): ThemeData собирается
  /// один раз — обращение из каждого build пересобирало её
  /// заново (сборка flex_color_scheme не из дешёвых).
  static ThemeData? _lightCache;

  static ThemeData get light =>
      _lightCache ??= _build(
        brightness: Brightness.light,
        palette: AppPalette.light,
      );

  /// Тёмная тема — «ночная стоянка»: глубокий морской фон,
  /// известняковый текст, приглушённые акценты. Включается
  /// настройкой темы в приложении (или отладочным APP_DARK).
  static ThemeData? _darkCache;

  static ThemeData get dark =>
      _darkCache ??= _build(
        brightness: Brightness.dark,
        palette: AppPalette.dark,
      );

  static ThemeData _build({
    required Brightness brightness,
    required AppPalette palette,
  }) {
    final isDark = brightness == Brightness.dark;

    final inkColor = palette.onSurface;
    final paperColor = palette.surface;
    final cardColor = palette.surfaceRaised;
    final elevatedColor = palette.surfaceElevated;
    final sandColor = palette.sand;
    final sandLightColor = palette.sandLight;
    final mutedColor = palette.onSurfaceMuted;
    final secondaryTextColor = palette.onSurfaceSecondary;
    final primaryColor = palette.info;
    final outlineColor = palette.outline;
    final outlineVariantColor = palette.outlineVariant;

    // Обе темы собираются одинаково: база flex_color_scheme одна и та же,
    // а все роли ColorScheme ниже берутся из AppPalette.
    final base = isDark
        ? FlexThemeData.dark(
            scheme: FlexScheme.aquaBlue,
            surfaceMode: FlexSurfaceMode.highScaffoldLowSurface,
            blendLevel: 12,
            appBarStyle: FlexAppBarStyle.primary,
            appBarOpacity: 1,
            useMaterial3: true,
            visualDensity: FlexColorScheme.comfortablePlatformDensity,
          )
        : FlexThemeData.light(
            scheme: FlexScheme.aquaBlue,
            surfaceMode: FlexSurfaceMode.highScaffoldLowSurface,
            blendLevel: 12,
            appBarStyle: FlexAppBarStyle.primary,
            appBarOpacity: 1,
            useMaterial3: true,
            visualDensity: FlexColorScheme.comfortablePlatformDensity,
          );

    final scheme = base.colorScheme.copyWith(
      primary: primaryColor,
      onPrimary: palette.onInfo,
      primaryContainer: sandLightColor,
      onPrimaryContainer: inkColor,
      secondary: palette.secondary,
      onSecondary: palette.onInfo,
      secondaryContainer: palette.secondaryContainer,
      onSecondaryContainer: inkColor,
      tertiary: palette.accentFill,
      onTertiary: palette.accentOn,
      tertiaryContainer: palette.accentContainer,
      onTertiaryContainer: inkColor,
      surface: cardColor,
      onSurface: inkColor,
      onSurfaceVariant: mutedColor,
      surfaceDim: palette.surfaceDim,
      surfaceBright: palette.surfaceBright,
      surfaceContainerLowest: palette.surfaceContainerLowest,
      surfaceContainerLow: cardColor,
      surfaceContainer: palette.surfaceContainer,
      surfaceContainerHigh: palette.surfaceContainerHigh,
      surfaceContainerHighest: palette.surfaceHighest,
      outline: outlineColor,
      outlineVariant: outlineVariantColor,
      shadow: palette.shadow,
      scrim: palette.scrim,
      inverseSurface: palette.inverseSurface,
      onInverseSurface: palette.onInverseSurface,
      inversePrimary: palette.inversePrimary,
      surfaceTint: Colors.transparent,
      error: palette.error,
      onError: palette.onError,
      errorContainer: palette.errorContainer,
      onErrorContainer: palette.onErrorContainer,
    );

    final text = base.textTheme.apply(
      fontFamily: kAppFontFamily,
      displayColor: inkColor,
      bodyColor: inkColor,
    );

    return base.copyWith(
      colorScheme: scheme,
      extensions: [palette],
      scaffoldBackgroundColor: paperColor,
      // Фокус-кольцо клавиатурной навигации — бирюзовое, заметное
      // на бумаге (B12).
      focusColor: primaryColor.withValues(alpha: 0.32),
      appBarTheme: AppBarTheme(
        backgroundColor: paperColor,
        foregroundColor: inkColor,
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        // Титульные AppBar — дисплейным Unbounded: «Избранное»
        // набрано тем же шрифтом, что и заголовки страниц.
        titleTextStyle: TextStyle(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 15,
          height: 1.15,
          color: inkColor,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: outlineVariantColor.withValues(alpha: 0.7),
        thickness: 1,
        space: 1,
        indent: 0,
        endIndent: 0,
      ),
      textTheme: text.copyWith(
        // Дисплей — Unbounded: названия регионов, POI и маршрутов.
        displayLarge: text.displayLarge?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.1,
          color: inkColor,
          fontSize: 29,
        ),
        displayMedium: text.displayMedium?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.12,
          color: inkColor,
          fontSize: 24,
        ),
        displaySmall: text.displaySmall?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.15,
          color: inkColor,
          fontSize: 20,
        ),
        headlineLarge: text.headlineLarge?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: 0,
          height: 1.15,
          color: inkColor,
          fontSize: 18,
        ),
        headlineMedium: text.headlineMedium?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          height: 1.12,
          color: inkColor,
          fontSize: 16,
        ),
        headlineSmall: text.headlineSmall?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          height: 1.15,
          color: inkColor,
          fontSize: 14,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.15,
          color: inkColor,
          fontSize: 15,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontFamily: kAppDisplayFontFamily,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.2,
          color: inkColor,
          fontSize: 13,
        ),
        titleSmall: text.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.08,
          color: inkColor,
          fontSize: 12,
        ),
        // Eyebrow — надписи «МАРШРУТ • 2.4 КМ»
        labelLarge: text.labelLarge?.copyWith(
          fontFamily: kAppMonoFontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: mutedColor,
          fontSize: AppText.label.fontSize,
          height: 1.2,
        ),
        labelMedium: text.labelMedium?.copyWith(
          fontFamily: kAppMonoFontFamily,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.6,
          color: mutedColor,
          fontSize: AppText.label.fontSize,
        ),
        labelSmall: text.labelSmall?.copyWith(
          fontFamily: kAppMonoFontFamily,
          fontWeight: FontWeight.w500,
          letterSpacing: 1.0,
          color: mutedColor,
          fontSize: AppText.label.fontSize,
          height: 1.2,
        ),
        bodyLarge: text.bodyLarge?.copyWith(
          height: 1.62,
          letterSpacing: -0.1,
          color: secondaryTextColor,
          fontSize: AppText.bodyL.fontSize,
        ),
        bodyMedium: text.bodyMedium?.copyWith(
          height: 1.55,
          letterSpacing: 0,
          color: secondaryTextColor,
          fontSize: AppText.body.fontSize,
        ),
        bodySmall: text.bodySmall?.copyWith(
          letterSpacing: 0.15,
          color: mutedColor,
          fontSize: AppText.caption.fontSize,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cardColor,
        shadowColor: palette.shadow.withValues(alpha: isDark ? 0.4 : 0.08),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: palette.cardBorder, width: 1),
        ),
        margin: EdgeInsets.zero,
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: sandLightColor,
        side: BorderSide(color: sandColor, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        labelStyle: text.labelSmall?.copyWith(
          fontFamily: kAppFontFamily,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          color: inkColor,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        labelPadding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      listTileTheme: base.listTileTheme.copyWith(
        tileColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        minLeadingWidth: 40,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: palette.onInfo,
          elevation: 0,
          shadowColor: palette.shadow.withValues(alpha: isDark ? 0.3 : 0.15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          // Подписи кнопок — 15 px w700, а не eyebrow-размер
          // labelLarge (12 px): раньше кнопки выглядели мелкими.
          textStyle: AppText.button,
          minimumSize: const Size(88, 44),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: palette.onInfo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: AppText.button,
          minimumSize: const Size(88, 44),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryColor,
          side: BorderSide(color: primaryColor, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          textStyle: AppText.button,
          minimumSize: const Size(88, 44),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          textStyle: AppText.button,
          // C1: тап-цель 44 по высоте — как у Elevated/Filled/Outlined
          // (было 40). Визуал не растёт: высота задаёт тап-цель,
          // кнопка остаётся плоской.
          minimumSize: const Size(64, 44),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: mutedColor,
          backgroundColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          padding: const EdgeInsets.all(12),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: palette.accentFill,
        foregroundColor: palette.accentOn,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.fab),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cardColor,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          borderSide: BorderSide(color: palette.controlOutline, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          borderSide: BorderSide(color: palette.controlOutline, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          borderSide: BorderSide(color: primaryColor, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          borderSide: BorderSide(color: palette.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          borderSide: BorderSide(color: palette.error, width: 2),
        ),
        labelStyle: text.bodyMedium?.copyWith(
          color: mutedColor,
        ),
        hintStyle: text.bodyMedium?.copyWith(
          color: mutedColor,
        ),
        errorStyle: text.bodySmall?.copyWith(
          color: palette.error,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: elevatedColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
        ),
        modalBackgroundColor: elevatedColor,
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: elevatedColor,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet),
        ),
        titleTextStyle: text.titleLarge?.copyWith(
          color: inkColor,
        ),
        contentTextStyle: text.bodyMedium?.copyWith(
          color: secondaryTextColor,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: elevatedColor,
        surfaceTintColor: Colors.transparent,
        textStyle: text.bodyMedium?.copyWith(color: inkColor),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: palette.onInverseSurface,
        ),
        actionTextColor: palette.inversePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.snackbar),
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 4,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: palette.inverseSurface,
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        textStyle: text.bodySmall?.copyWith(
          color: palette.onInverseSurface,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        preferBelow: true,
        verticalOffset: 8,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primaryColor,
        linearTrackColor: sandColor,
        circularTrackColor: sandColor,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primaryColor,
        inactiveTrackColor: sandColor,
        thumbColor: primaryColor,
        overlayColor: primaryColor.withValues(alpha: 0.12),
        valueIndicatorColor: primaryColor,
        valueIndicatorTextStyle: text.bodySmall?.copyWith(
          color: palette.onInfo,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primaryColor,
        unselectedLabelColor: mutedColor,
        indicatorColor: primaryColor,
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        dividerColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        // Высота ряда = габарит капсулы шелла (capsuleHeight
        // 52) минус вертикальный воздух пилюли (2×4): сама
        // капсула задаёт height явно при построении.
        height: 44,
        indicatorColor:
            primaryColor.withValues(alpha: 0.14),
        labelBehavior:
            NavigationDestinationLabelBehavior.alwaysShow,
        // Значки ряда стали мельче (требование владельца):
        // композиция «иконка + подпись» компактнее по высоте.
        iconTheme:
            WidgetStateProperty.resolveWith((states) {
          final color = states.contains(WidgetState.selected)
              ? primaryColor
              : mutedColor;

          return IconThemeData(color: color, size: 20);
        }),
        labelTextStyle:
            WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return text.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: primaryColor,
              // Плотный интерлиньяж и кегль помельче (требование
              // владельца): пять пунктов ряда не режутся границей
              // ячейки даже на узком телефоне.
              height: 1,
              fontSize:
                  _kCapsuleLabelFontSize,
            );
          }
          return text.labelSmall?.copyWith(
            color: mutedColor,
            height: 1,
            fontSize: _kCapsuleLabelFontSize,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cardColor,
        elevation: 0,
        indicatorColor: primaryColor.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(
          color: primaryColor,
          size: 24,
        ),
        unselectedIconTheme: IconThemeData(
          color: mutedColor,
          size: 24,
        ),
        labelType: NavigationRailLabelType.all,
        selectedLabelTextStyle: text.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: primaryColor,
        ),
        unselectedLabelTextStyle: text.labelSmall?.copyWith(
          color: mutedColor,
        ),
      ),
    );
  }
}

