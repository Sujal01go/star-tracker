import 'package:astro_track/astronomy/astronomy_engine.dart';
import 'package:astro_track/astronomy/celestial_details_helper.dart';
import 'package:astro_track/data/star_catalogue_repository.dart';
import 'package:astro_track/models/constellation.dart';
import 'package:astro_track/models/deep_sky_object.dart';
import 'package:astro_track/models/observation_time.dart';
import 'package:astro_track/models/observer_location.dart';
import 'package:astro_track/models/star.dart';
import 'package:astro_track/rendering/star_rendering_style.dart';
import 'package:astro_track/screens/star_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Expanded star-hopping catalogue & celestial details', () {
    test('star_hopping.json loads >15,000 mag <= 7.0 Hipparcos stars', () async {
      final repo = StarCatalogueRepository();
      await repo.loadCatalogue();

      expect(repo.allStars.length, 232);
      expect(repo.starHoppingStars.length, greaterThan(15000));
      expect(
        repo.starHoppingStars.every((s) => s.apparentMagnitude <= 7.05),
        isTrue,
      );
      expect(repo.search('HIP 39953'), isNotEmpty);
    });

    test('CelestialDetailsHelper estimates temperature & observing tips', () {
      const hotStar = Star(
        id: 'HIP 24436',
        name: 'Rigel',
        commonName: 'Rigel',
        rightAscension: 78.6345,
        declination: -8.2016,
        apparentMagnitude: 0.13,
        colorIndexBv: -0.03,
        distanceLy: 863,
        spectralType: 'B8Ia',
      );
      final details = CelestialDetailsHelper.forStar(hotStar);
      expect(details.estimatedTempKelvin, greaterThan(9000));
      expect(details.absoluteMagnitude, isNotNull);
      expect(details.equipmentLabel, 'Naked eye');

      const orionNebula = DeepSkyObject(
        id: 'M42',
        name: 'Orion Nebula',
        catalogueIdentifiers: ['M42', 'NGC 1976'],
        objectType: 'Emission nebula',
        rightAscension: 83.8221,
        declination: -5.3911,
        apparentMagnitude: 4.0,
        distanceLightYears: 1344,
        angularSizeMajorArcminutes: 65,
        angularSizeMinorArcminutes: 60,
        constellation: 'Ori',
        description: 'Bright star-forming nebula in Orion.',
        visibilityClass: 'featured',
        source: 'OpenNGC',
      );
      final dsoDetails = CelestialDetailsHelper.forDeepSky(orionNebula);
      expect(dsoDetails.observingTip, contains('UHC'));
      expect(dsoDetails.bestSeason, isNotEmpty);
    });

    test('FixedTargetVisibilityCalculator returns 24h schedule for M42', () {
      final engine = AstronomyEngine(
        location: ObserverLocation(
          latitude: 28.6139,
          longitude: 77.2090,
          name: 'New Delhi',
        ),
        time: ObservationTime.manual(
          DateTime.utc(2026, 12, 25, 16, 30),
        ),
      );
      final schedule = FixedTargetVisibilityCalculator.computeSchedule(
        id: 'M42',
        name: 'Orion Nebula',
        rightAscensionDeg: 83.8221,
        declinationDeg: -5.3911,
        apparentMagnitude: 4.0,
        engine: engine,
      );
      expect(schedule.planets, hasLength(1));
      final w = schedule.planets.first;
      expect(w.peakAltitude, greaterThan(40.0));
      expect(w.darkSkyIntervals, isNotEmpty);
      expect(
        CelestialDetailsHelper.compactWindowLine(schedule, darkSkyOnly: true),
        isNotEmpty,
      );
    });
  });

  group('StarDetailsScreen supports stars, nebulae, and constellations', () {
    final engine = AstronomyEngine(
      location: ObserverLocation(
        latitude: 28.6139,
        longitude: 77.2090,
        name: 'New Delhi',
      ),
      time: ObservationTime.manual(
        DateTime.utc(2026, 12, 25, 16, 30),
      ),
    );
    final style = StarRenderingStyle();

    testWidgets('renders Orion Nebula details and visibility timings', (
      tester,
    ) async {
      const m42 = DeepSkyObject(
        id: 'M42',
        name: 'Orion Nebula',
        catalogueIdentifiers: ['M42', 'NGC 1976'],
        aliases: ['Great Orion Nebula'],
        objectType: 'Emission nebula',
        rightAscension: 83.8221,
        declination: -5.3911,
        apparentMagnitude: 4.0,
        distanceLightYears: 1344,
        angularSizeMajorArcminutes: 65,
        angularSizeMinorArcminutes: 60,
        constellation: 'Ori',
        description: 'Bright star-forming nebula in Orion.',
        visibilityClass: 'featured',
        source: 'OpenNGC',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StarDetailsScreen(
            deepSkyObject: m42,
            astronomyEngine: engine,
            style: style,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Orion Nebula'), findsOneWidget);
      expect(find.text('Observing & Physical Details'), findsOneWidget);
      expect(find.text('When to see it (next 24h)'), findsOneWidget);
      expect(find.text('Best evening season'), findsOneWidget);
    });

    testWidgets('renders Constellation details and visibility timings', (
      tester,
    ) async {
      const orion = Constellation(
        id: 'ORI',
        name: 'Orion',
        englishName: 'The Hunter',
        centerRa: 83.0,
        centerDec: 5.0,
        lines: [],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: StarDetailsScreen(
            constellation: orion,
            astronomyEngine: engine,
            style: style,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Orion'), findsOneWidget);
      expect(find.text('When to see it (next 24h)'), findsOneWidget);
    });
  });
}
