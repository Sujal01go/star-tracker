import 'package:astro_track/astronomy/sky_events_calculator.dart';
import 'package:astro_track/widgets/sky_events_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SkyEventsCalculator (offline)', () {
    test('Computes upcoming Moon phases, meteor peaks, and sorts chronologically', () {
      final start = DateTime.utc(2026, 12, 26, 0, 0);
      final events = SkyEventsCalculator.computeEvents(
        startUtc: start,
        horizonDays: 60,
      );

      expect(events, isNotEmpty);
      // Sorted chronologically
      for (var i = 1; i < events.length; i++) {
        expect(
          events[i].eventTimeUtc.isBefore(events[i - 1].eventTimeUtc),
          isFalse,
        );
      }

      final moonPhases = events
          .where((e) => e.kind == SkyEventKind.moonPhase)
          .toList();
      // ~2 lunar cycles in 60 days => at least 7 quarter/full/new events
      expect(moonPhases.length, greaterThanOrEqualTo(7));

      final meteors = events
          .where((e) => e.kind == SkyEventKind.meteorShower)
          .toList();
      // Quadrantids peak is Jan 3, 2027
      expect(meteors.any((m) => m.title.contains('Quadrantids')), isTrue);
    });

    test('SkyEvent JSON roundtrip preserves fields cleanly for isolates', () {
      final raw = SkyEventsCalculator.computeSerialized({
        'startMs': DateTime.utc(2026, 12, 26).millisecondsSinceEpoch,
        'horizonDays': 30,
      });
      final restored = raw.map(SkyEvent.fromJson).toList();
      expect(restored.length, raw.length);
      expect(restored.first.title, isNotEmpty);
    });
  });

  group('SkyEventsCard widget', () {
    testWidgets('Filters events by category and dispatches tap callback', (
      tester,
    ) async {
      final ref = DateTime.utc(2026, 12, 26, 12, 0);
      final events = [
        SkyEvent(
          id: 'm1',
          kind: SkyEventKind.moonPhase,
          title: 'New Moon',
          subtitle: 'Darkest skies for deep-sky observing',
          eventTimeUtc: ref.add(const Duration(days: 3)),
          targetPlanetId: 'MOON',
          highlight: true,
        ),
        SkyEvent(
          id: 'p1',
          kind: SkyEventKind.conjunction,
          title: 'Venus & Saturn',
          subtitle: 'Close pass · 1.8° apart in the sky',
          eventTimeUtc: ref.add(const Duration(days: 5)),
          targetPlanetId: 'VEN',
          highlight: true,
        ),
        SkyEvent(
          id: 's1',
          kind: SkyEventKind.meteorShower,
          title: 'Quadrantids peak',
          subtitle: 'Up to ~110/hr · Pre-dawn peak',
          eventTimeUtc: ref.add(const Duration(days: 8)),
          targetRaDeg: 230,
          targetDecDeg: 49,
          highlight: true,
        ),
      ];

      SkyEvent? tapped;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SkyEventsCard(
                events: events,
                loading: false,
                referenceUtc: ref,
                onSelectEvent: (e) => tapped = e,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Upcoming sky events'), findsOneWidget);
      expect(find.text('New Moon'), findsOneWidget);
      expect(find.text('Venus & Saturn'), findsOneWidget);
      expect(find.text('Quadrantids peak'), findsOneWidget);

      await tester.tap(find.text('Meteors'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Quadrantids peak'), findsOneWidget);
      expect(find.text('New Moon'), findsNothing);

      await tester.tap(find.text('Quadrantids peak'));
      expect(tapped?.id, 's1');
    });
  });
}
