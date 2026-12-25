import 'package:flutter/material.dart';
import '../app/theme.dart';
import '../astronomy/astronomy_engine.dart';
import '../data/constellation_repository.dart';
import '../data/deep_sky_catalogue_repository.dart';
import '../data/star_catalogue_repository.dart';
import '../models/planet.dart';
import '../models/star.dart';
import '../rendering/star_rendering_style.dart';
import '../sensors/device_orientation_service.dart';
import '../services/preferences_service.dart';
import '../widgets/cosmic_floating_nav_bar.dart';
import '../widgets/observatory_motion.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'sky_map_screen.dart';
import 'solar_system_home_screen.dart';
import 'telescope_setup_screen.dart';

/// Central navigation shell for AstroTrack Alpine Slate UI.
class CosmicMainScreen extends StatefulWidget {
  final StarCatalogueRepository starRepository;
  final ConstellationRepository constellationRepository;
  final AstronomyEngine astronomyEngine;
  final DeviceOrientationService orientationService;
  final PreferencesService? preferencesService;
  final int initialTabIndex;

  const CosmicMainScreen({
    super.key,
    required this.starRepository,
    required this.constellationRepository,
    required this.astronomyEngine,
    required this.orientationService,
    this.preferencesService,
    this.initialTabIndex = 1,
  });

  @override
  State<CosmicMainScreen> createState() => _CosmicMainScreenState();
}

class _CosmicMainScreenState extends State<CosmicMainScreen> {
  late int _currentIndex;
  final GlobalKey<SkyMapScreenState> _skyMapKey =
      GlobalKey<SkyMapScreenState>();
  final DeepSkyCatalogueRepository _deepSkyRepository =
      DeepSkyCatalogueRepository();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTabIndex;
  }

  void _navigateToTab(int index) {
    if (_currentIndex == index) return;
    setState(() => _currentIndex = index);
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          astronomyEngine: widget.astronomyEngine,
          orientationService: widget.orientationService,
          style:
              widget.preferencesService?.loadRenderingStyle() ??
              const StarRenderingStyle(),
          preferencesService: widget.preferencesService,
          onStyleChanged: (newStyle) {
            widget.preferencesService?.saveRenderingStyle(newStyle);
          },
        ),
      ),
    );
  }

  void _trackPlanetInSkyMap(Planet planet) {
    setState(() => _currentIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _skyMapKey.currentState?.centerOnPlanet(planet);
    });
  }

  void _trackStarInSkyMap(Star star) {
    setState(() => _currentIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _skyMapKey.currentState?.centerOnStar(star);
    });
  }

  void _trackCoordinatesInSkyMap(double raDeg, double decDeg, String label) {
    setState(() => _currentIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _skyMapKey.currentState?.pointAtEquatorial(
        raDeg: raDeg,
        decDeg: decDeg,
        label: label,
      );
    });
  }

  void _selectSearchResult(SearchResult result) {
    setState(() => _currentIndex = 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final skyMap = _skyMapKey.currentState;
      if (skyMap == null) return;

      if (result.planet != null) {
        skyMap.centerOnPlanet(result.planet!);
      } else if (result.constellation != null) {
        skyMap.centerOnConstellation(result.constellation!);
      } else if (result.star != null) {
        skyMap.centerOnStar(result.star!);
      } else if (result.deepSkyObject != null) {
        skyMap.centerOnDeepSkyObject(result.deepSkyObject!);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: AstroTrackColors.background,
      body: FadeIndexedStack(
        index: _currentIndex,
        children: [
          // Tab 0: Tonight dashboard, twilight status, 24h planet timings & planner
          SolarSystemHomeScreen(
            astronomyEngine: widget.astronomyEngine,
            starRepository: widget.starRepository,
            isActive: _currentIndex == 0,
            onOpenSkyMap: () => _navigateToTab(1),
            onTrackPlanet: _trackPlanetInSkyMap,
            onTrackStar: _trackStarInSkyMap,
            onTrackCoordinates: _trackCoordinatesInSkyMap,
            onOpenTelescope: () => _navigateToTab(3),
            onOpenDrawer: _openSettings,
          ),

          // Tab 1: Interactive Sky Map Canvas & Star Tracker
          SkyMapScreen(
            key: _skyMapKey,
            isActive: _currentIndex == 1,
            starRepository: widget.starRepository,
            constellationRepository: widget.constellationRepository,
            astronomyEngine: widget.astronomyEngine,
            orientationService: widget.orientationService,
            preferencesService: widget.preferencesService,
          ),

          // Tab 2: Search and live observing suggestions
          SearchScreen(
            repository: widget.starRepository,
            constellationRepository: widget.constellationRepository,
            astronomyEngine: widget.astronomyEngine,
            style:
                widget.preferencesService?.loadRenderingStyle() ??
                const StarRenderingStyle(),
            deepSkyRepository: _deepSkyRepository,
            initialTab: SearchTab.planets,
            embedded: true,
            showObservingSuggestions: true,
            isActive: _currentIndex == 2,
            onSelectResult: _selectSearchResult,
          ),

          // Tab 3: Live instruments and telescope setup
          TelescopeSetupScreen(
            orientationService: widget.orientationService,
            isActive: _currentIndex == 3,
          ),
        ],
      ),
      bottomNavigationBar: CosmicPrimaryNavBar(
        currentIndex: _currentIndex,
        onTap: _navigateToTab,
        items: const [
          CosmicNavItem(
            icon: Icons.nights_stay_outlined,
            activeIcon: Icons.nights_stay,
            label: 'Tonight',
          ),
          CosmicNavItem(
            icon: Icons.radar_outlined,
            activeIcon: Icons.radar,
            label: 'Sky Map',
          ),
          CosmicNavItem(
            icon: Icons.search,
            activeIcon: Icons.search,
            label: 'Search',
          ),
          CosmicNavItem(
            icon: Icons.explore_outlined,
            activeIcon: Icons.explore,
            label: 'Setup',
          ),
        ],
      ),
    );
  }
}
