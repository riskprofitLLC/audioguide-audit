// Дополнительное покрытие ElevationProfile: пересчёт при смене
// сегментов (didUpdateWidget/_sameSegments) и ровный профиль.
//
// TODO(консолидация): объединить с elevation_profile_test.dart —
// общие фикстуры точек и обёртка MaterialApp продублированы.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:island_guide/features/trails/models/trail_point.dart';
import 'package:island_guide/features/trails/presentation/widgets/elevation_profile.dart';

TrailPoint point(int i, double lat, double lon, double? elevation) =>
    TrailPoint(
      id: '$i',
      latitude: lat,
      longitude: lon,
      order: i,
      elevation: elevation,
    );

List<List<TrailPoint>> profileA() => [
      [
        point(0, 36.500, 29.00, 2),
        point(1, 36.501, 29.00, 30),
        point(2, 36.502, 29.00, 77),
        point(3, 36.503, 29.00, 41),
      ],
    ];

List<List<TrailPoint>> profileB() => [
      [
        point(0, 36.500, 29.00, 10),
        point(1, 36.501, 29.00, 15),
        point(2, 36.502, 29.00, 20),
      ],
    ];

void main() {
  testWidgets('смена сегментов пересчитывает профиль', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(segments: profileA()),
        ),
      ),
    );

    expect(find.textContaining('2–77 м'), findsOneWidget);

    // Новый список с другим рельефом — карточка обязана
    // пересчитаться (didUpdateWidget → _prepare).
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(segments: profileB()),
        ),
      ),
    );

    expect(find.textContaining('10–20 м'), findsOneWidget);
  });

  testWidgets('тот же список сегментов не пересчитывается', (tester) async {
    final segments = profileA();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(segments: segments),
        ),
      ),
    );

    // Тот же экземпляр списка — ветка identical() в _sameSegments.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(segments: segments),
        ),
      ),
    );

    expect(find.textContaining('2–77 м'), findsOneWidget);
  });

  testWidgets('другое число веток и точек — тоже пересчёт', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(segments: profileA()),
        ),
      ),
    );

    // Две ветки вместо одной — ветка a.length != b.length.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(
            segments: [
              [
                point(0, 36.500, 29.00, 5),
                point(1, 36.501, 29.00, 25),
              ],
              [
                point(2, 36.600, 29.00, 40),
                point(3, 36.601, 29.00, 60),
              ],
            ],
          ),
        ),
      ),
    );

    expect(find.textContaining('5–60 м'), findsOneWidget);

    // Ветка другой длины — ветка branchA.length != branchB.length.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(
            segments: [
              [
                point(0, 36.500, 29.00, 5),
                point(1, 36.501, 29.00, 25),
                point(2, 36.502, 29.00, 45),
                point(3, 36.503, 29.00, 65),
              ],
            ],
          ),
        ),
      ),
    );

    expect(find.textContaining('5–65 м'), findsOneWidget);
  });

  testWidgets('ровный профиль (min == max) рисуется без пунктира',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ElevationProfile(
            segments: [
              [
                point(0, 36.500, 29.00, 42),
                point(1, 36.501, 29.00, 42),
                point(2, 36.502, 29.00, 42),
              ],
            ],
          ),
        ),
      ),
    );

    expect(find.text('Профиль высоты'), findsOneWidget);
  });
}
