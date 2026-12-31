import 'package:flutter/material.dart';

/// Дизайн-токены «Маркировки»: радиусы, тени, отступы, анимации.
///
/// Цвета живут в `AppColors`/`AppPalette` — здесь только геометрия
/// системы, чтобы виджеты не расползались по магическим числам.
abstract class AppRadius {
  /// Волосная рамка (1 px).
  static const double hairline = 1;

  /// Миниатюрные скругления (2 px) — точки-индикаторы.
  static const double xs = 2;

  /// Точечные элементы (3 px).
  static const double mini = 3;

  /// Плитки списков и мелкие блоки (4 px).
  static const double tile = 4;

  /// Мелкие плашки и квадраты глифов (4 px).
  static const double badge = 4;

  /// Карточки и крупные блоки (6 px) — «полевая карточка».
  static const double card = 6;

  /// Крупные блоки внутри карточек и чипы (8 px).
  static const double block = 8;

  /// Нижние шторки и диалоги (16 px).
  static const double sheet = 16;

  /// Плавающая капсула навигации (24 px).
  static const double capsule = 24;

  /// Снекбары (10 px).
  static const double snackbar = 10;

  /// Круглые кнопки действий (12 px).
  static const double fab = 12;

  /// Полноценная «пилюля».
  static const double pill = 999;
}

/// Политика теней: карточки и панели плоские, тень только у
/// плавающих элементов (кнопки на карте, капсула навигации).
abstract class AppShadows {
  static List<BoxShadow> floating(Color ink) => [
        BoxShadow(
          color: ink.withValues(alpha: 0.14),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: ink.withValues(alpha: 0.06),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ];
}

/// Базовая вертикальная шкала отступов.
abstract class AppSpace {
  static const double xs = 8;
  static const double s = 12;
  static const double m = 16;
  static const double l = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

/// Константы анимаций: короткие, 150–340 мс, плавные кривые.
abstract class AppMotion {
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration normal = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 340);
  static const Curve curve = Curves.easeOutCubic;
  static const Curve pop = Curves.easeOutBack;
}

/// Семейства шрифтов приложения (офлайн-бандл, кириллица).
///
/// Дисплей — Unbounded (указатели, заголовки), текст — Onest,
/// утилитарные подписи — JetBrains Mono (координаты, метки, номера).
const kAppFontFamily = 'Onest';
const kAppDisplayFontFamily = 'Unbounded';
const kAppMonoFontFamily = 'JetBrainsMono';

/// Типографическая шкала «Маркировки».
abstract class AppText {
  /// Крупные дисплейные моменты: сплэш, пустые состояния.
  static const TextStyle display = TextStyle(
    fontFamily: kAppDisplayFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 30,
    height: 1.1,
  );

  /// Заголовки страниц.
  static const TextStyle h1 = TextStyle(
    fontFamily: kAppDisplayFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 22,
    height: 1.12,
  );

  /// Заголовок точки/маршрута на телефоне.
  static const TextStyle h2 = TextStyle(
    fontFamily: kAppDisplayFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 18,
    height: 1.12,
  );

  /// Подзаголовки статьи (markdown `##`).
  static const TextStyle h3 = TextStyle(
    fontFamily: kAppDisplayFontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 16,
    height: 1.25,
  );

  /// Статья POI (текст — главное).
  static const TextStyle bodyL = TextStyle(
    fontFamily: kAppFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 16,
    height: 1.7,
  );

  /// Основной текст UI (списки, шторки).
  static const TextStyle body = TextStyle(
    fontFamily: kAppFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 14,
    height: 1.55,
  );

  /// Подписи и вторичные тексты.
  static const TextStyle caption = TextStyle(
    fontFamily: kAppFontFamily,
    fontWeight: FontWeight.w400,
    fontSize: 12,
    height: 1.4,
  );

  /// Кнопочные подписи.
  static const TextStyle button = TextStyle(
    fontFamily: kAppFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 15,
    letterSpacing: 0.2,
  );

  /// Eyebrow-строки: CAPS, моноширинный трекинг.
  static const TextStyle eyebrow = TextStyle(
    fontFamily: kAppMonoFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 11,
    height: 1.2,
    letterSpacing: 1.0,
  );

  /// Eyebrow-вариант для надзаголовков карточек.
  static const TextStyle eyebrowMuted = TextStyle(
    fontFamily: kAppMonoFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 11,
    height: 1.2,
    letterSpacing: 0.8,
  );

  /// Подписи бейджей («№ 5», категории).
  static const TextStyle badge = TextStyle(
    fontFamily: kAppMonoFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 12,
    height: 1.25,
    letterSpacing: 0.4,
  );

  /// Мета-строки (подписи под заголовками).
  static const TextStyle meta = TextStyle(
    fontFamily: kAppMonoFontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 12,
    height: 1.35,
    letterSpacing: 0.3,
  );

  /// Крупный заголовок-герой на деталях.
  static const TextStyle headline = TextStyle(
    fontFamily: kAppDisplayFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 26,
    height: 1.08,
  );

  /// Заголовок секции списка.
  static const TextStyle sectionTitle = TextStyle(
    fontFamily: kAppDisplayFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 14,
    letterSpacing: -0.2,
    height: 1.3,
  );

  /// Подписи чипов и фильтров.
  static const TextStyle chip = TextStyle(
    fontFamily: kAppFontFamily,
    fontWeight: FontWeight.w700,
    fontSize: 13,
    height: 1.3,
  );

  /// Мелкие подписи — подписи капсулы, чипы-метки.
  static const TextStyle label = TextStyle(
    fontFamily: kAppMonoFontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 11,
    letterSpacing: 1.0,
    height: 1.2,
  );

  /// Заголовок карточки поверх фото.
  static const TextStyle cardTitle = TextStyle(
    fontFamily: kAppDisplayFontFamily,
    fontWeight: FontWeight.w500,
    fontSize: 17,
    height: 1.18,
  );

  /// Множитель размера буквицы относительно базового текста.
  static const double dropCapFactor = 2.05;
}
