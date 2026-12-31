import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Brightness, SystemUiOverlayStyle;

/// Палитра аудиогида — «Маркировка» (редизайн).
///
/// Светлая тема — холодный известняк, глубокие чернила и красная
/// краска пешей маркировки (единственный яркий акцент). Тёмная —
/// «ночная стоянка»: глубокий морской фон, известняковый текст.
abstract class AppColors {
  // Базовые цвета «Маркировки»
  static const ink = Color(0xFF10292A);
  static const chalk = Color(0xFFF1F2ED);
  static const sea = Color(0xFF1B5E6B);
  static const pine = Color(0xFF2F6B4F);
  static const blaze = Color(0xFFD63A2A);
  static const blazeDark = Color(0xFFA82A1D);
  // Алиасы прежних имён ролей (совместимость со старыми местами).
  static const signal = blaze;
  static const signalDark = blazeDark;
  static const chart = chalk;
  static const depth = sea;
  static const shoal = pine;
  // Красный для выделенного текста в статьях (==…==): темнее blaze,
  // заметнее на известняке (контраст ~5.9:1).
  static const redText = Color(0xFFB3261A);
  // Синий для второго ударного выделения в админке (++**…**++).
  static const blueText = Color(0xFF2563EB);
  static const redTextDark = Color(0xFFFF8A75);
  static const blueTextDark = Color(0xFF8AB4F8);

  /// Цвет красного ударения по теме.
  static Color redTextOf(Brightness b) =>
      b == Brightness.dark ? redTextDark : redText;

  /// Цвет синего ударения по теме.
  static Color blueTextOf(Brightness b) =>
      b == Brightness.dark ? blueTextDark : blueText;
  static const sandLight = Color(0xFFE7E9E2);
  static const sand = Color(0xFFDDE0D8);
  static const card = Color(0xFFFFFFFF);

  // ---- Цветовые РОЛИ ----

  /// Фон экрана (известняк).
  static const surface = chalk;

  /// Фон карточек/шторок (белый лист).
  static const surfaceRaised = card;

  /// Основной текст на фоне.
  static const onSurface = ink;

  /// Вторичный текст (между основным и приглушённым).
  static const onSurfaceSecondary = Color(0xFF2F4849);

  /// Приглушённый текст (контраст ≥4.5:1 на известняке).
  static const onSurfaceMuted = Color(0xFF4E6263);

  /// Акцент: только избранное, выделение и главное действие.
  static const accent = blaze;

  /// Заливка под белым текстом/значком (контраст ≥4.5:1).
  static const accentFill = Color(0xFFC03626);

  /// Акцентный текст на светлом фоне (контраст ≥4.5:1).
  static const accentText = Color(0xFFB8301F);

  /// Текст/иконки НА акценте.
  static const accentOn = Color(0xFFFFFFFF);

  /// Текст/иконки на тёмных скримах поверх фото.
  static const onScrim = Color(0xFFFFFFFF);

  /// Тёмный скрим поверх фото/видео.
  static const scrimDark = Color(0xFF000000);

  /// «Чернильный» скрим поверх фото (градиент обложек карточек).
  static const scrimInk = Color(0xFF10292A);

  /// Информационный акцент (морская бирюза).
  static const info = sea;

  // Семантические токены (M3 + custom)
  static const surfaceVariant = Color(0xFFD5D9D0);
  static const outline = Color(0xFF6E7F7E);
  static const outlineVariant = Color(0xFFC9CEC4);
  static const controlOutline = Color(0xFF6E7F7E);
  static const cardBorder = Color(0xFFD3D7CD);
  static const brandPrimary = sea;
  static const brandAccent = blaze;
  static const success = Color(0xFF276B2B);
  static const warning = Color(0xFF8A5200);
  static const error = Color(0xFFB42318);
  static const errorContainer = Color(0xFFF9DEDB);

  // Служебные цвета карты: маркеры, маршруты, заглушки.
  static const mapPoi = Color(0xFF1B5E6B);
  static const mapTrail = Color(0xFFD63A2A);
  static const mapTrailMuted = Color(0xFFE39A8F);

  /// Маркер «Вы здесь».
  static const mapUser = Color(0xFF2563EB);

  /// Прослушанная точка на карте — выцветший известняк.
  static const mapListened = Color(0xFFB9C0B4);

  // Плашка запрета пеших маршрутов.
  static const alertTint = Color(0xFFF7E8C8);
  static const alertInk = Color(0xFF7A4A0A);

  /// Hex-строка MapLibre из роли [color].
  static String mapHex(Color color) {
    final argb = color.toARGB32();

    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;

    return '#${_hex2(r)}${_hex2(g)}${_hex2(b)}'.toUpperCase();
  }

  static String _hex2(int value) =>
      value.toRadixString(16).padLeft(2, '0');

  /// Стиль системных панелей по яркости темы.
  static SystemUiOverlayStyle systemUiOverlayStyle(
    Brightness brightness,
    Color navBarColor,
  ) {
    final dark = brightness == Brightness.dark;

    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: navBarColor,
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    );
  }
}

/// Ролевая палитра экрана в ThemeExtension.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceElevated,
    required this.onSurface,
    required this.onSurfaceSecondary,
    required this.onSurfaceMuted,
    required this.accent,
    required this.accentFill,
    required this.accentText,
    required this.accentOn,
    this.accentDark = AppColors.blazeDark,
    required this.info,
    this.onInfo = AppColors.accentOn,
    required this.sand,
    required this.sandLight,
    required this.outline,
    required this.outlineVariant,
    required this.controlOutline,
    required this.cardBorder,
    required this.secondary,
    required this.secondaryContainer,
    required this.accentContainer,
    required this.selectedContainer,
    required this.selectedContainerStrong,
    required this.neutralContainer,
    required this.surfaceHighest,
    required this.surfaceContainer,
    required this.surfaceContainerHigh,
    required this.surfaceContainerLowest,
    required this.surfaceDim,
    required this.surfaceBright,
    required this.chipSurface,
    required this.chipEdge,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.error,
    required this.onError,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.scrimInk,
    required this.inverseSurface,
    required this.onInverseSurface,
    required this.inversePrimary,
    required this.shadow,
    required this.scrim,
    required this.success,
    required this.warning,
  });

  /// Светлая тема — «Маркировка».
  static const AppPalette light = AppPalette(
    surface: AppColors.chalk,
    surfaceRaised: AppColors.card,
    surfaceElevated: AppColors.card,
    onSurface: AppColors.ink,
    onSurfaceSecondary: AppColors.onSurfaceSecondary,
    onSurfaceMuted: AppColors.onSurfaceMuted,
    accent: AppColors.blaze,
    accentFill: AppColors.accentFill,
    accentText: AppColors.accentText,
    accentOn: Colors.white,
    info: AppColors.sea,
    onInfo: Colors.white,
    sand: AppColors.sand,
    sandLight: AppColors.sandLight,
    outline: AppColors.outline,
    outlineVariant: AppColors.outlineVariant,
    controlOutline: AppColors.controlOutline,
    cardBorder: AppColors.cardBorder,
    secondary: AppColors.pine,
    secondaryContainer: Color(0xFFD8E6DC),
    accentContainer: Color(0xFFE4CAC1),
    selectedContainer: Color(0xFFCAD6D1),
    selectedContainerStrong: Color(0xFFC2D0CD),
    neutralContainer: Color(0xFFC5CAC5),
    surfaceHighest: AppColors.surfaceVariant,
    surfaceContainer: AppColors.sandLight,
    surfaceContainerHigh: AppColors.sand,
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceDim: AppColors.sandLight,
    surfaceBright: Color(0xFFFFFFFF),
    chipSurface: AppColors.sandLight,
    chipEdge: AppColors.outline,
    errorContainer: AppColors.errorContainer,
    onErrorContainer: Color(0xFF7A1F14),
    error: AppColors.error,
    onError: Colors.white,
    warningContainer: AppColors.alertTint,
    onWarningContainer: AppColors.alertInk,
    scrimInk: AppColors.ink,
    inverseSurface: AppColors.ink,
    onInverseSurface: AppColors.chalk,
    inversePrimary: Color(0xFF7FC4CF),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    success: AppColors.success,
    warning: AppColors.warning,
  );

  /// Тёмная тема — «ночная стоянка».
  static const AppPalette dark = AppPalette(
    surface: Color(0xFF0A191A),
    surfaceRaised: Color(0xFF162F30),
    surfaceElevated: Color(0xFF1F3B3C),
    onSurface: Color(0xFFEDEFE8),
    onSurfaceSecondary: Color(0xFFC7D2CE),
    onSurfaceMuted: Color(0xFFA9B8B4),
    accent: Color(0xFFE85D4A),
    accentFill: Color(0xFFCE4231),
    accentText: Color(0xFFFF8A75),
    accentOn: Colors.white,
    accentDark: Color(0xFFF08A70),
    info: Color(0xFF7FC4CF),
    onInfo: Color(0xFF0A191A),
    sand: Color(0xFF1E3A3B),
    sandLight: Color(0xFF173031),
    outline: Color(0xFF8FA5A2),
    outlineVariant: Color(0xFF24403F),
    controlOutline: Color(0xFF718B88),
    cardBorder: Color(0xFF2A4B4D),
    secondary: Color(0xFF8FC7A8),
    secondaryContainer: Color(0xFF1B3A33),
    accentContainer: Color(0xFF3D3836),
    selectedContainer: Color(0xFF264547),
    selectedContainerStrong: Color(0xFF2A4B4D),
    neutralContainer: Color(0xFF394F4E),
    surfaceHighest: Color(0xFF24403F),
    surfaceContainer: Color(0xFF122829),
    surfaceContainerHigh: Color(0xFF1B3435),
    surfaceContainerLowest: Color(0xFF0A191A),
    surfaceDim: Color(0xFF0A191A),
    surfaceBright: Color(0xFF24403F),
    chipSurface: Color(0xFF173031),
    chipEdge: Color(0xFF8FA5A2),
    errorContainer: Color(0xFF3D2422),
    onErrorContainer: Color(0xFFF6CFC8),
    error: Color(0xFFF2A398),
    onError: Color(0xFF3D0F0A),
    warningContainer: Color(0xFF3E2E14),
    onWarningContainer: Color(0xFFF5C97B),
    scrimInk: Color(0xFF1E3A3B),
    inverseSurface: Color(0xFFE4E7DF),
    onInverseSurface: Color(0xFF10292A),
    inversePrimary: Color(0xFF1B5E6B),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    success: Color(0xFF8FCB9B),
    warning: Color(0xFFEDB168),
  );

  /// Палитра текущей темы.
  static AppPalette of(BuildContext context) {
    return Theme.of(context).extension<AppPalette>() ?? light;
  }

  final Color surface;
  final Color surfaceRaised;
  final Color surfaceElevated;
  final Color onSurface;
  final Color onSurfaceSecondary;
  final Color onSurfaceMuted;
  final Color accent;
  final Color accentFill;
  final Color accentText;
  final Color accentOn;
  final Color accentDark;
  final Color info;
  final Color onInfo;
  final Color sand;
  final Color sandLight;
  final Color outline;
  final Color outlineVariant;
  final Color controlOutline;
  final Color cardBorder;
  final Color secondary;
  final Color secondaryContainer;
  final Color accentContainer;
  final Color selectedContainer;
  final Color selectedContainerStrong;
  final Color neutralContainer;
  final Color surfaceHighest;
  final Color surfaceContainer;
  final Color surfaceContainerHigh;
  final Color surfaceContainerLowest;
  final Color surfaceDim;
  final Color surfaceBright;
  final Color chipSurface;
  final Color chipEdge;
  final Color errorContainer;
  final Color onErrorContainer;
  final Color error;
  final Color onError;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color scrimInk;
  final Color inverseSurface;
  final Color onInverseSurface;
  final Color inversePrimary;
  final Color shadow;
  final Color scrim;
  final Color success;
  final Color warning;

  @override
  AppPalette copyWith({
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceElevated,
    Color? onSurface,
    Color? onSurfaceSecondary,
    Color? onSurfaceMuted,
    Color? accent,
    Color? accentFill,
    Color? accentText,
    Color? accentOn,
    Color? accentDark,
    Color? info,
    Color? onInfo,
    Color? sand,
    Color? sandLight,
    Color? outline,
    Color? outlineVariant,
    Color? controlOutline,
    Color? cardBorder,
    Color? secondary,
    Color? secondaryContainer,
    Color? accentContainer,
    Color? selectedContainer,
    Color? selectedContainerStrong,
    Color? neutralContainer,
    Color? surfaceHighest,
    Color? surfaceContainer,
    Color? surfaceContainerHigh,
    Color? surfaceContainerLowest,
    Color? surfaceDim,
    Color? surfaceBright,
    Color? chipSurface,
    Color? chipEdge,
    Color? errorContainer,
    Color? onErrorContainer,
    Color? error,
    Color? onError,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? scrimInk,
    Color? inverseSurface,
    Color? onInverseSurface,
    Color? inversePrimary,
    Color? shadow,
    Color? scrim,
    Color? success,
    Color? warning,
  }) {
    return AppPalette(
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      onSurface: onSurface ?? this.onSurface,
      onSurfaceSecondary: onSurfaceSecondary ?? this.onSurfaceSecondary,
      onSurfaceMuted: onSurfaceMuted ?? this.onSurfaceMuted,
      accent: accent ?? this.accent,
      accentFill: accentFill ?? this.accentFill,
      accentText: accentText ?? this.accentText,
      accentOn: accentOn ?? this.accentOn,
      accentDark: accentDark ?? this.accentDark,
      info: info ?? this.info,
      onInfo: onInfo ?? this.onInfo,
      sand: sand ?? this.sand,
      sandLight: sandLight ?? this.sandLight,
      outline: outline ?? this.outline,
      outlineVariant: outlineVariant ?? this.outlineVariant,
      controlOutline: controlOutline ?? this.controlOutline,
      cardBorder: cardBorder ?? this.cardBorder,
      secondary: secondary ?? this.secondary,
      secondaryContainer: secondaryContainer ?? this.secondaryContainer,
      accentContainer: accentContainer ?? this.accentContainer,
      selectedContainer: selectedContainer ?? this.selectedContainer,
      selectedContainerStrong:
          selectedContainerStrong ?? this.selectedContainerStrong,
      neutralContainer: neutralContainer ?? this.neutralContainer,
      surfaceHighest: surfaceHighest ?? this.surfaceHighest,
      surfaceContainer: surfaceContainer ?? this.surfaceContainer,
      surfaceContainerHigh:
          surfaceContainerHigh ?? this.surfaceContainerHigh,
      surfaceContainerLowest:
          surfaceContainerLowest ?? this.surfaceContainerLowest,
      surfaceDim: surfaceDim ?? this.surfaceDim,
      surfaceBright: surfaceBright ?? this.surfaceBright,
      chipSurface: chipSurface ?? this.chipSurface,
      chipEdge: chipEdge ?? this.chipEdge,
      errorContainer: errorContainer ?? this.errorContainer,
      onErrorContainer: onErrorContainer ?? this.onErrorContainer,
      error: error ?? this.error,
      onError: onError ?? this.onError,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      scrimInk: scrimInk ?? this.scrimInk,
      inverseSurface: inverseSurface ?? this.inverseSurface,
      onInverseSurface: onInverseSurface ?? this.onInverseSurface,
      inversePrimary: inversePrimary ?? this.inversePrimary,
      shadow: shadow ?? this.shadow,
      scrim: scrim ?? this.scrim,
      success: success ?? this.success,
      warning: warning ?? this.warning,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) {
      return this;
    }

    return AppPalette(
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      surfaceElevated:
          Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      onSurface: Color.lerp(onSurface, other.onSurface, t)!,
      onSurfaceSecondary:
          Color.lerp(onSurfaceSecondary, other.onSurfaceSecondary, t)!,
      onSurfaceMuted:
          Color.lerp(onSurfaceMuted, other.onSurfaceMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentFill: Color.lerp(accentFill, other.accentFill, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      accentOn: Color.lerp(accentOn, other.accentOn, t)!,
      accentDark: Color.lerp(accentDark, other.accentDark, t)!,
      info: Color.lerp(info, other.info, t)!,
      onInfo: Color.lerp(onInfo, other.onInfo, t)!,
      sand: Color.lerp(sand, other.sand, t)!,
      sandLight: Color.lerp(sandLight, other.sandLight, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      outlineVariant:
          Color.lerp(outlineVariant, other.outlineVariant, t)!,
      controlOutline:
          Color.lerp(controlOutline, other.controlOutline, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      secondaryContainer:
          Color.lerp(secondaryContainer, other.secondaryContainer, t)!,
      accentContainer:
          Color.lerp(accentContainer, other.accentContainer, t)!,
      selectedContainer:
          Color.lerp(selectedContainer, other.selectedContainer, t)!,
      selectedContainerStrong: Color.lerp(
          selectedContainerStrong, other.selectedContainerStrong, t)!,
      neutralContainer:
          Color.lerp(neutralContainer, other.neutralContainer, t)!,
      surfaceHighest:
          Color.lerp(surfaceHighest, other.surfaceHighest, t)!,
      surfaceContainer:
          Color.lerp(surfaceContainer, other.surfaceContainer, t)!,
      surfaceContainerHigh: Color.lerp(
          surfaceContainerHigh, other.surfaceContainerHigh, t)!,
      surfaceContainerLowest: Color.lerp(
          surfaceContainerLowest, other.surfaceContainerLowest, t)!,
      surfaceDim: Color.lerp(surfaceDim, other.surfaceDim, t)!,
      surfaceBright: Color.lerp(surfaceBright, other.surfaceBright, t)!,
      chipSurface: Color.lerp(chipSurface, other.chipSurface, t)!,
      chipEdge: Color.lerp(chipEdge, other.chipEdge, t)!,
      errorContainer:
          Color.lerp(errorContainer, other.errorContainer, t)!,
      onErrorContainer:
          Color.lerp(onErrorContainer, other.onErrorContainer, t)!,
      error: Color.lerp(error, other.error, t)!,
      onError: Color.lerp(onError, other.onError, t)!,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer:
          Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      scrimInk: Color.lerp(scrimInk, other.scrimInk, t)!,
      inverseSurface:
          Color.lerp(inverseSurface, other.inverseSurface, t)!,
      onInverseSurface:
          Color.lerp(onInverseSurface, other.onInverseSurface, t)!,
      inversePrimary:
          Color.lerp(inversePrimary, other.inversePrimary, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
    );
  }
}
