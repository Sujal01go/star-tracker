import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:astro_track/astronomy/planetary_ephemeris.dart';
import 'package:astro_track/data/constellation_repository.dart';
import 'package:astro_track/data/star_catalogue_repository.dart';
import 'package:astro_track/models/sky_position.dart';
import 'package:astro_track/models/star.dart';
import 'package:astro_track/rendering/sky_projection.dart';
import 'package:astro_track/rendering/star_map_painter.dart';
import 'package:astro_track/rendering/star_rendering_style.dart';
import 'package:astro_track/widgets/celestial_icons.dart';

void main() {
  group('Star-hopping catalogue integrity', () {
    test('star_hopping.json has >4,000 valid non-overlapping Hipparcos stars', () {
      final curated = StarCatalogueRepository();
      final curatedIds = curated.allStars.map((s) => s.id).toSet();

      final raw = File('assets/catalogues/star_hopping.json').readAsStringSync();
      final rows = jsonDecode(raw) as List<dynamic>;
      expect(rows.length, greaterThan(4000));

      final seen = <String>{};
      for (final item in rows) {
        final row = item as List<dynamic>;
        expect(row.length, greaterThanOrEqualTo(4));
        final id = 'HIP ${(row[0] as num).toInt()}';
        final ra = (row[1] as num).toDouble();
        final dec = (row[2] as num).toDouble();
        final mag = (row[3] as num).toDouble();

        expect(curatedIds.contains(id), isFalse, reason: 'Overlap with curated: $id');
        expect(seen.contains(id), isFalse, reason: 'Duplicate ID: $id');
        expect(ra, inInclusiveRange(0.0, 360.0));
        expect(dec, inInclusiveRange(-90.0, 90.0));
        expect(mag, lessThanOrEqualTo(7.05));
        seen.add(id);
      }
    });

    test('StarMapPainter shows star-hopping stars only at deep zoom (FOV <= 30°)', () {
      const hopStar = Star(
        id: 'HIP 123456',
        name: 'HIP 123456',
        rightAscension: 100.0,
        declination: 10.0,
        apparentMagnitude: 5.4,
      );
      const pos = SkyPosition(azimuth: 180.0, altitude: 45.0);

      Map<String, Offset> renderAtFov(double fov) {
        Map<String, Offset> offsets = {};
        final painter = StarMapPainter(
          stars: const [],
          starPositions: const {},
          starHoppingStars: const [hopStar],
          starHoppingPositions: const {'HIP 123456': pos},
          constellations: const [],
          projection: SkyProjection(
            centerAzimuth: 180.0,
            centerAltitude: 45.0,
            fieldOfView: fov,
            viewportSize: const Size(800, 600),
          ),
          style: const StarRenderingStyle(
            showConstellationLines: false,
            showConstellationNames: false,
            showConstellationArt: false,
            showCelestialGrid: false,
            showHorizon: false,
          ),
          onRenderedPositions: (m) => offsets = m,
        );
        painter.paint(Canvas(ui.PictureRecorder()), const Size(800, 600));
        return offsets;
      }

      expect(renderAtFov(100.0), isNot(contains('HIP 123456')));
      expect(renderAtFov(45.0), isNot(contains('HIP 123456')));
      expect(renderAtFov(35.0), isNot(contains('HIP 123456')));
      expect(renderAtFov(28.0), contains('HIP 123456'));
      expect(renderAtFov(15.0), contains('HIP 123456'));
    });
  });

  group('Celestial icons rendering', () {
    testWidgets('PlanetIcon, StarGlyphIcon, and ConstellationIcon render cleanly', (
      tester,
    ) async {
      final starRepo = StarCatalogueRepository();
      final conRepo = ConstellationRepository();
      final bodies = [
        ...PlanetaryEphemeris.computeAllPlanets(DateTime.utc(2026, 12, 25)),
        ...PlanetaryEphemeris.computeAdditionalBodies(DateTime.utc(2026, 12, 25)),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Wrap(
                children: [
                  for (final body in bodies) PlanetIcon(planet: body, size: 32),
                  StarGlyphIcon(
                    color: const Color(0xFFB5D2FF),
                    apparentMagnitude: -1.46,
                    size: 32,
                  ),
                  for (final con in conRepo.allConstellations.take(12))
                    ConstellationIcon(
                      constellation: con,
                      starRepository: starRepo,
                      size: 32,
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(PlanetIcon), findsNWidgets(bodies.length));
      expect(find.byType(StarGlyphIcon), findsOneWidget);
      expect(find.byType(ConstellationIcon), findsNWidgets(12));
    });
  });
}
