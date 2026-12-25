import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:astro_track/astronomy/astronomy_engine.dart';
import 'package:astro_track/data/star_catalogue_repository.dart';
import 'package:astro_track/screens/solar_system_home_screen.dart';

void main() {
  testWidgets('SolarSystemHomeScreen renders Tonight dashboard and planner', (
    tester,
  ) async {
    final astronomyEngine = AstronomyEngine();
    final starRepo = StarCatalogueRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: SolarSystemHomeScreen(
          astronomyEngine: astronomyEngine,
          starRepository: starRepo,
          isActive: true,
          onOpenSkyMap: () {},
          onTrackPlanet: (_) {},
          onOpenTelescope: () {},
          onOpenDrawer: () {},
        ),
      ),
    );

    await tester.pump();

    expect(find.text('Tonight'), findsOneWidget);
    expect(find.text('Planet timings'), findsOneWidget);
    expect(find.text('Open sky map'), findsOneWidget);
    expect(find.text('Upcoming sky events'), findsOneWidget);
    expect(find.text('Session planner'), findsNothing);
    expect(find.text('More sky details'), findsOneWidget);
  });
}
