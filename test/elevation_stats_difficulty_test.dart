import 'package:flutter/material.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/trails/models/trail_point.dart';
import 'package:island_guide/features/trails/utils/elevation_stats.dart';
import 'package:island_guide/l10n/app_localizations.dart';

/// Накопление подъёма в конце ветки (хвостовой перепад выше шумодава)
/// и метки сложности «средний»/«требует подготовки».
void main() {
  TrailPoint p(double ele) => TrailPoint(
    id: 'p',
    latitude: 36.0,
    longitude: 29.0,
    order: 0,
    elevation: ele,
  );

  group('computeElevationStats — хвостовой перепад', () {
    test('подъём в самом конце ветки считается (pending >= порога)', () {
      // шумодав 2 м: монотонный подъём копится в pending,
      // на последней точке хвостовой перепад уходит в ascent
      final stats = computeElevationStats([p(100), p(101), p(102), p(103), p(105)]);
      expect(stats.ascent, greaterThanOrEqualTo(5));
      expect(stats.descent, 0);
    });

    test('спуск в конце ветки уходит в descent', () {
      final stats = computeElevationStats([p(105), p(104), p(103), p(102), p(100)]);
      expect(stats.descent, greaterThanOrEqualTo(5));
      expect(stats.ascent, 0);
    });
  });

  group('elevationDifficultyLabel', () {
    ElevationStats stats(double ascent) => ElevationStats(
      minElevation: 0,
      maxElevation: ascent,
      ascent: ascent,
      descent: 0,
      startElevation: 0,
      finishElevation: ascent,
    );

    test('пустая статистика — лёгкий', () {
      expect(
        elevationDifficultyLabel(const ElevationStats(
          minElevation: double.nan,
          maxElevation: double.nan,
          ascent: double.nan,
          descent: double.nan,
        )),
        'лёгкий',
      );
    });

    test('подъём 150–399 м — средний', () {
      expect(elevationDifficultyLabel(stats(200)), 'средний');
      expect(elevationDifficultyLabel(stats(399)), 'средний');
    });

    test('подъём от 400 м — требует подготовки', () {
      expect(elevationDifficultyLabel(stats(400)), 'требует подготовки');
      expect(elevationDifficultyLabel(stats(1200)), 'требует подготовки');
    });

    test('граница 150 м — лёгкий', () {
      expect(elevationDifficultyLabel(stats(149)), 'лёгкий');
      expect(elevationDifficultyLabel(stats(150)), 'средний');
    });
  });

  group('elevationDifficultyLabelL10n', () {
    test('те же границы через ARB', () async {
      final l10n = await AppLocalizations.delegate.load(const Locale('ru'));
      ElevationStats stats(double ascent) => ElevationStats(
        minElevation: 0,
        maxElevation: ascent,
        ascent: ascent,
        descent: 0,
        startElevation: 0,
        finishElevation: ascent,
      );
      expect(elevationDifficultyLabelL10n(l10n, stats(100)), l10n.difficultyEasy);
      expect(elevationDifficultyLabelL10n(l10n, stats(200)), l10n.difficultyMedium);
      expect(elevationDifficultyLabelL10n(l10n, stats(500)), l10n.difficultyHard);
    });
  });
}
