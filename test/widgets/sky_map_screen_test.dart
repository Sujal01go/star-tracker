import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:astro_track/app/app.dart';
import 'package:astro_track/astronomy/astronomy_engine.dart';
import 'package:astro_track/data/constellation_repository.dart';
import 'package:astro_track/data/star_catalogue_repository.dart';
import 'package:astro_track/sensors/device_orientation_service.dart';

void main() {
  testWidgets('Tonight Open sky map button switches to SkyMapScreen', (
    tester,
  ) async {
    final starRepo = StarCatalogueRepository();
    final conRepo = ConstellationRepository();
    final astronomyEngine = AstronomyEngine();
    final orientationService = DeviceOrientationService();

    await tester.pumpWidget(
      AstroTrackApp(
        starRepository: starRepo,
        constellationRepository: conRepo,
        astronomyEngine: astronomyEngine,
        orientationService: orientationService,
        initialTabIndex: 0,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 650));

    final openSkyMap = find.text('Open sky map').first;
    await tester.ensureVisible(openSkyMap);
    await tester.pump();
    await tester.tap(openSkyMap);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.location_on_outlined), findsOneWidget);
  });

  testWidgets('AstroTrackApp loads and displays SkyMapScreen with HUD controls', (
    tester,
  ) async {
    final starRepo = StarCatalogueRepository();
    final conRepo = ConstellationRepository();
    final astronomyEngine = AstronomyEngine();
    final orientationService = DeviceOrientationService();

    await tester.pumpWidget(
      AstroTrackApp(
        starRepository: starRepo,
        constellationRepository: conRepo,
        astronomyEngine: astronomyEngine,
        orientationService: orientationService,
        initialTabIndex: 1,
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // Verify Location indicator is present
    expect(find.byIcon(Icons.location_on_outlined), findsOneWidget);

    // Verify Search (header + nav bar) and Settings icon buttons are present
    expect(find.byIcon(Icons.search), findsWidgets);
    expect(find.byIcon(Icons.settings), findsOneWidget);

    // Verify Control cluster icons are present and Layers expands cleanly
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.remove), findsOneWidget);
    final layersToggle = find.byIcon(Icons.layers_outlined);
    expect(layersToggle, findsOneWidget);
    await tester.tap(layersToggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byIcon(Icons.hub_outlined), findsOneWidget);
    expect(find.byIcon(Icons.grid_4x4), findsOneWidget);
  });
}
