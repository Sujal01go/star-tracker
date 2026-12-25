import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:astro_track/astronomy/astronomy_engine.dart';
import 'package:astro_track/astronomy/planet_visibility.dart';
import 'package:astro_track/models/observation_time.dart';
import 'package:astro_track/models/observer_location.dart';
import 'package:astro_track/widgets/planet_visibility_timeline.dart';

void main() {
  group('PlanetVisibilityCalculator', () {
    final startUtc = DateTime.utc(2026, 12, 25, 14, 0, 0);
    final location = ObserverLocation.newDelhi;

    test('Returns major Solar System bodies excluding Sun and Earth', () {
      final schedule = PlanetVisibilityCalculator.computeSchedule(
        startUtc: startUtc,
        location: location,
        duration: const Duration(hours: 24),
        sampleStep: const Duration(minutes: 15),
      );

      final ids = schedule.planets.map((p) => p.planetId).toSet();
      expect(ids, isNot(contains('SUN')));
      expect(ids, isNot(contains('EARTH')));
      expect(ids, containsAll(['MOON', 'MER', 'VEN', 'MAR', 'JUP', 'SAT']));
      expect(schedule.nightIntervals, isNotEmpty);
    });

    test('Refined horizon crossings lie within 0.5° of 0° altitude', () {
      final schedule = PlanetVisibilityCalculator.computeSchedule(
        startUtc: startUtc,
        location: location,
        duration: const Duration(hours: 24),
        sampleStep: const Duration(minutes: 10),
        onlyPlanetId: 'JUP',
      );

      final jupiter = schedule.planets.single;
      for (final interval in jupiter.horizonIntervals) {
        if (!interval.startsAtWindowEdge) {
          final engine = AstronomyEngine(
            location: location,
            time: ObservationTime.manual(interval.startUtc),
          );
          final alt = engine.planetPositions['JUP']!.altitude;
          engine.dispose();
          expect(alt.abs(), lessThan(0.5));
        }
        if (!interval.endsAtWindowEdge) {
          final engine = AstronomyEngine(
            location: location,
            time: ObservationTime.manual(interval.endUtc),
          );
          final alt = engine.planetPositions['JUP']!.altitude;
          engine.dispose();
          expect(alt.abs(), lessThan(0.5));
        }
      }
    });

    test('Dark-sky intervals satisfy bodyAlt >= 0° and sunAlt <= -6° at midpoint', () {
      final schedule = PlanetVisibilityCalculator.computeSchedule(
        startUtc: startUtc,
        location: location,
        duration: const Duration(hours: 24),
        sampleStep: const Duration(minutes: 10),
      );

      for (final planet in schedule.planets) {
        for (final span in planet.darkSkyIntervals) {
          expect(span.endUtc.isAfter(span.startUtc), isTrue);
          final midMs =
              span.startUtc.millisecondsSinceEpoch +
              (span.endUtc.millisecondsSinceEpoch -
                      span.startUtc.millisecondsSinceEpoch) ~/
                  2;
          final mid = DateTime.fromMillisecondsSinceEpoch(midMs, isUtc: true);
          final engine = AstronomyEngine(
            location: location,
            time: ObservationTime.manual(mid),
          );
          final bodyAlt = engine.planetPositions[planet.planetId]!.altitude;
          final sunAlt = engine.planetPositions['SUN']!.altitude;
          engine.dispose();

          expect(bodyAlt, greaterThanOrEqualTo(-0.3));
          expect(
            sunAlt,
            lessThanOrEqualTo(PlanetVisibilityCalculator.civilTwilightDeg + 0.3),
          );
        }
      }
    });

    test('JSON serialization roundtrips cleanly for isolate transport', () {
      final raw = PlanetVisibilityCalculator.computeSerialized({
        'startMs': startUtc.millisecondsSinceEpoch,
        'latitude': location.latitude,
        'longitude': location.longitude,
        'altitudeMeters': location.altitudeMeters,
        'locationName': location.name,
        'durationMinutes': 24 * 60,
        'sampleMinutes': 20,
        'applyRefraction': false,
        'onlyPlanetId': 'SAT',
      });
      final restored = PlanetVisibilitySchedule.fromJson(raw);
      expect(restored.planets, hasLength(1));
      expect(restored.planets.single.planetId, 'SAT');
      expect(restored.windowDuration, const Duration(hours: 24));
    });
  });

  group('PlanetVisibilityTimeline Widget', () {
    testWidgets('Switches modes and triggers planet selection callback', (
      tester,
    ) async {
      final startUtc = DateTime.utc(2026, 12, 25, 14, 0, 0);
      final schedule = PlanetVisibilityCalculator.computeSchedule(
        startUtc: startUtc,
        location: ObserverLocation.newDelhi,
        duration: const Duration(hours: 24),
        sampleStep: const Duration(minutes: 20),
      );

      String? selectedId;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PlanetVisibilityTimeline(
                schedule: schedule,
                onSelectPlanet: (id) => selectedId = id,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Planet timings'), findsOneWidget);
      expect(find.text('Dark sky'), findsOneWidget);
      expect(find.text('Rise–Set'), findsOneWidget);
      for (final name in [
        'Moon',
        'Mercury',
        'Venus',
        'Mars',
        'Jupiter',
        'Saturn',
        'Uranus',
        'Neptune',
        'Pluto',
      ]) {
        expect(find.text(name), findsOneWidget, reason: 'Missing $name row');
      }

      await tester.tap(find.text('Rise–Set'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('Jupiter'));
      await tester.pump();
      expect(selectedId, 'JUP');
    });

    test('Computes visibility timings for minor bodies like Ceres', () {
      final schedule = PlanetVisibilityCalculator.computeSchedule(
        startUtc: DateTime.utc(2026, 12, 25, 16, 13),
        location: ObserverLocation.newDelhi,
        sampleStep: const Duration(minutes: 20),
        onlyPlanetId: 'CER',
      );
      expect(schedule.planets, hasLength(1));
      expect(schedule.planets.single.planetId, 'CER');
    });

    testWidgets('PlanetLiveVisibilityBanner shows live visible-until status', (
      tester,
    ) async {
      final schedule = PlanetVisibilityCalculator.computeSchedule(
        startUtc: DateTime.utc(2026, 12, 25, 16, 13),
        location: ObserverLocation.newDelhi,
        sampleStep: const Duration(minutes: 15),
        onlyPlanetId: 'JUP',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlanetLiveVisibilityBanner(
              window: schedule.planets.single,
              schedule: schedule,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('VISIBLE NOW'), findsOneWidget);
      expect(find.textContaining('Visible until'), findsOneWidget);
    });
  });
}
