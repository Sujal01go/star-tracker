import 'dart:ui' as ui;

import 'package:astro_track/models/planet.dart';
import 'package:astro_track/models/sky_position.dart';
import 'package:astro_track/rendering/sky_projection.dart';
import 'package:astro_track/rendering/star_map_painter.dart';
import 'package:astro_track/rendering/star_rendering_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SkyProjection.bearingTo returns right direction and angle', () {
    final projection = SkyProjection(
      centerAzimuth: 90.0,
      centerAltitude: 30.0,
      fieldOfView: 60.0,
      viewportSize: const Size(400, 800),
    );

    final rightTarget = const SkyPosition(
      azimuth: 180.0,
      altitude: 30.0,
    );
    final bearingRight = projection.bearingTo(rightTarget);
    expect(bearingRight.direction.dx, greaterThan(0.8));
    expect(bearingRight.angleDegrees, greaterThan(65.0));

    final oppositeTarget = const SkyPosition(
      azimuth: 270.0,
      altitude: -30.0,
    );
    final bearingOpposite = projection.bearingTo(oppositeTarget);
    expect(bearingOpposite.angleDegrees, closeTo(180.0, 0.5));
  });

  test('StarMapPainter draws highlight reticle and off-screen pointer cleanly', () {
    const jupiter = Planet(
      id: 'JUP',
      name: 'Jupiter',
      type: PlanetType.jupiter,
      symbol: '♃',
      rightAscension: 80.0,
      declination: 20.0,
      apparentMagnitude: -2.2,
      eclipticLongitude: 80.0,
      eclipticLatitude: 0.0,
      distanceAu: 4.5,
      illuminatedFraction: 0.99,
      phaseName: 'Gibbous',
      angularDiameterArcsec: 42.0,
      baseColor: Color(0xFFD8BA92),
    );

    // On-screen highlight
    final onScreenProj = SkyProjection(
      centerAzimuth: 180.0,
      centerAltitude: 45.0,
      fieldOfView: 60.0,
      viewportSize: const Size(400, 800),
    );
    final onScreenPos = const SkyPosition(
      azimuth: 180.0,
      altitude: 45.0,
    );

    final rec1 = ui.PictureRecorder();
    StarMapPainter(
      stars: const [],
      starPositions: const {},
      planets: const [jupiter],
      planetPositions: {'JUP': onScreenPos},
      constellations: const [],
      projection: onScreenProj,
      style: const StarRenderingStyle(),
      selectedStarId: 'JUP',
      selectedTargetPosition: onScreenPos,
      selectedTargetLabel: 'Jupiter',
      reticlePulse: 0.3,
    ).paint(Canvas(rec1), const Size(400, 800));
    expect(rec1.endRecording().approximateBytesUsed, greaterThan(0));

    // Off-screen pointer
    final offScreenPos = const SkyPosition(
      azimuth: 20.0,
      altitude: 10.0,
    );
    final rec2 = ui.PictureRecorder();
    StarMapPainter(
      stars: const [],
      starPositions: const {},
      planets: const [jupiter],
      planetPositions: {'JUP': offScreenPos},
      constellations: const [],
      projection: onScreenProj,
      style: const StarRenderingStyle(),
      selectedStarId: 'JUP',
      selectedTargetPosition: offScreenPos,
      selectedTargetLabel: 'Jupiter',
      reticlePulse: 0.6,
    ).paint(Canvas(rec2), const Size(400, 800));
    expect(rec2.endRecording().approximateBytesUsed, greaterThan(0));
  });
}
