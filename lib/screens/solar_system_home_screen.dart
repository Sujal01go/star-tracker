import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;

import '../app/theme.dart';
import '../astronomy/astronomy_engine.dart';
import '../astronomy/planet_visibility.dart';
import '../data/star_catalogue_repository.dart';
import '../models/observation_time.dart';
import '../models/observer_location.dart';
import '../models/planet.dart';
import '../models/sky_position.dart';
import '../models/star.dart';
import '../widgets/celestial_icons.dart';
import '../widgets/observatory_motion.dart';
import '../widgets/planet_thumbnail.dart';
import '../widgets/planet_visibility_timeline.dart';

/// Observing dashboard for live sky movement, upcoming targets, and planning.
class SolarSystemHomeScreen extends StatefulWidget {
  final AstronomyEngine astronomyEngine;
  final StarCatalogueRepository starRepository;
  final bool isActive;
  final VoidCallback onOpenSkyMap;
  final void Function(Planet planet) onTrackPlanet;
  final void Function(Star star)? onTrackStar;
  final VoidCallback onOpenTelescope;
  final VoidCallback onOpenDrawer;

  const SolarSystemHomeScreen({
    super.key,
    required this.astronomyEngine,
    required this.starRepository,
    required this.isActive,
    required this.onOpenSkyMap,
    required this.onTrackPlanet,
    this.onTrackStar,
    required this.onOpenTelescope,
    required this.onOpenDrawer,
  });

  @override
  State<SolarSystemHomeScreen> createState() => _SolarSystemHomeScreenState();
}

class _SolarSystemHomeScreenState extends State<SolarSystemHomeScreen> {
  static const _usefulAltitude = 20.0;
  static const _sampleMinutes = 10;
  static const _forecastSteps = 18;
  static const _sessionDurations = [30, 60, 90];

  int _sessionMinutes = 60;
  bool _showMoreDetails = false;
  final List<String> _plannedTargetIds = [];
  List<Star>? _catalogueTargets;
  String? _forecastCacheKey;
  String? _requestedForecastKey;
  String? _forecastError;
  bool _forecastLoading = false;
  DateTime? _forecastStart;
  List<_TargetForecast> _forecastCache = const [];
  String? _visibilityCacheKey;
  String? _requestedVisibilityKey;
  PlanetVisibilitySchedule? _visibilitySchedule;
  bool _visibilityLoading = false;
  String? _visibilityError;

  @override
  void initState() {
    super.initState();
    widget.astronomyEngine.addListener(_onAstronomyChanged);
  }

  @override
  void didUpdateWidget(covariant SolarSystemHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.astronomyEngine != widget.astronomyEngine) {
      oldWidget.astronomyEngine.removeListener(_onAstronomyChanged);
      widget.astronomyEngine.addListener(_onAstronomyChanged);
      _clearForecastCache();
    }
    if (oldWidget.starRepository != widget.starRepository) {
      _catalogueTargets = null;
      _clearForecastCache();
    }
  }

  @override
  void dispose() {
    widget.astronomyEngine.removeListener(_onAstronomyChanged);
    super.dispose();
  }

  void _onAstronomyChanged() {
    if (mounted && widget.isActive) setState(() {});
  }

  void _clearForecastCache() {
    _forecastCacheKey = null;
    _requestedForecastKey = null;
    _forecastError = null;
    _forecastLoading = false;
    _forecastStart = null;
    _forecastCache = const [];
    _visibilityCacheKey = null;
    _requestedVisibilityKey = null;
    _visibilitySchedule = null;
    _visibilityLoading = false;
    _visibilityError = null;
  }

  List<_ObservingTarget> _targets() {
    final planets = widget.astronomyEngine.planets
        .where((planet) => !planet.isSun && planet.type != PlanetType.earth)
        .map(_ObservingTarget.forPlanet);
    final stars =
        (_catalogueTargets ??=
                widget.starRepository.allStars
                    .where(
                      (star) => star.isFamous && star.apparentMagnitude <= 3.0,
                    )
                    .toList()
                  ..sort(
                    (a, b) =>
                        a.apparentMagnitude.compareTo(b.apparentMagnitude),
                  ))
            .take(24)
            .map(_ObservingTarget.forStar);

    return [...planets, ...stars];
  }

  Map<String, SkyPosition> _currentPositions(List<_ObservingTarget> targets) {
    final positions = <String, SkyPosition>{};
    final stars = <Star>[];
    for (final target in targets) {
      if (target.planet case final planet?) {
        final position = widget.astronomyEngine.solarSystemPositions[planet.id];
        if (position != null) positions[target.id] = position;
      } else if (target.star case final star?) {
        stars.add(star);
      }
    }
    positions.addAll(widget.astronomyEngine.computeBatch(stars));
    return positions;
  }

  String _forecastKey(List<_ObservingTarget> targets) {
    final engine = widget.astronomyEngine;
    final now = engine.time.utcDateTime;
    final location = engine.location;
    final timeBucket = now.minute ~/ 5;
    final key = [
      now.year,
      now.month,
      now.day,
      now.hour,
      timeBucket,
      location.latitude.toStringAsFixed(4),
      location.longitude.toStringAsFixed(4),
      location.altitudeMeters.toStringAsFixed(0),
      targets.map((target) => target.id).join(','),
    ].join('|');
    return key;
  }

  void _scheduleForecasts(List<_ObservingTarget> targets, String key) {
    if (_forecastCacheKey == key || _requestedForecastKey == key) return;

    _requestedForecastKey = key;
    final engine = widget.astronomyEngine;
    final baseTime = engine.time.utcDateTime;
    final location = engine.location;
    final payload = <String, Object?>{
      'utcMillis': baseTime.millisecondsSinceEpoch,
      'latitude': location.latitude,
      'longitude': location.longitude,
      'altitudeMeters': location.altitudeMeters,
      'targets': [
        for (final target in targets)
          {
            'id': target.id,
            'isPlanet': target.planet != null,
            'rightAscension':
                target.planet?.rightAscension ?? target.star!.rightAscension,
            'declination':
                target.planet?.declination ?? target.star!.declination,
            'magnitude': target.star?.apparentMagnitude ?? 0.0,
            'coordinateEpoch': target.star?.coordinateEpoch ?? 2000.0,
            'properMotionRa': target.star?.properMotionRaMasYr,
            'properMotionDec': target.star?.properMotionDecMasYr,
          },
      ],
    };

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.isActive || _requestedForecastKey != key) {
        if (_requestedForecastKey == key) _requestedForecastKey = null;
        return;
      }
      setState(() {
        _forecastLoading = true;
        _forecastError = null;
      });
      compute<Map<String, Object?>, List<Map<String, Object?>>>(
            _calculateForecasts,
            payload,
            debugLabel: 'sky session forecast',
          )
          .then((rows) {
            if (!mounted || _requestedForecastKey != key) return;
            final targetsById = {
              for (final target in targets) target.id: target,
            };
            setState(() {
              _forecastStart = baseTime;
              _forecastCache = [
                for (final row in rows)
                  if (targetsById[row['id']] case final target?)
                    _TargetForecast(
                      target,
                      (row['altitudes'] as List<Object?>)
                          .map((altitude) => (altitude as num?)?.toDouble())
                          .toList(growable: false),
                    ),
              ];
              _forecastCacheKey = key;
              _forecastLoading = false;
              _forecastError = null;
            });
          })
          .catchError((Object error) {
            if (!mounted || _requestedForecastKey != key) return;
            setState(() {
              _forecastLoading = false;
              _forecastError = 'Could not calculate the sky forecast.';
            });
          });
    });
  }

  void _scheduleVisibilityTimings() {
    final engine = widget.astronomyEngine;
    final now = engine.time.utcDateTime;
    final location = engine.location;
    final timeBucket = now.minute ~/ 5;
    final key = [
      now.year,
      now.month,
      now.day,
      now.hour,
      timeBucket,
      location.latitude.toStringAsFixed(3),
      location.longitude.toStringAsFixed(3),
      location.altitudeMeters.toStringAsFixed(0),
      engine.applyRefraction ? 1 : 0,
    ].join('|');

    if (_visibilityCacheKey == key || _requestedVisibilityKey == key) return;
    _requestedVisibilityKey = key;

    final args = <String, Object?>{
      'startMs': now.millisecondsSinceEpoch,
      'latitude': location.latitude,
      'longitude': location.longitude,
      'altitudeMeters': location.altitudeMeters,
      'locationName': location.name,
      'durationMinutes': 24 * 60,
      'sampleMinutes': 10,
      'applyRefraction': engine.applyRefraction,
    };

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.isActive || _requestedVisibilityKey != key) {
        if (_requestedVisibilityKey == key) _requestedVisibilityKey = null;
        return;
      }
      setState(() {
        _visibilityLoading = true;
        _visibilityError = null;
      });
      compute<Map<String, Object?>, Map<String, Object?>>(
            PlanetVisibilityCalculator.computeSerialized,
            args,
            debugLabel: 'planet visibility timings',
          )
          .then((serialized) {
            if (!mounted || _requestedVisibilityKey != key) return;
            final schedule = PlanetVisibilitySchedule.fromJson(serialized);
            setState(() {
              _visibilitySchedule = schedule;
              _visibilityCacheKey = key;
              _visibilityLoading = false;
              _visibilityError = null;
            });
          })
          .catchError((Object error) {
            if (!mounted || _requestedVisibilityKey != key) return;
            setState(() {
              _visibilityLoading = false;
              _visibilityError = 'Could not calculate planet timings.';
            });
          });
    });
  }

  Widget _buildPlanetTimingsSection() {
    final schedule = _visibilitySchedule;
    if (schedule != null) {
      return PlanetVisibilityTimeline(
        schedule: schedule,
        onSelectPlanet: (planetId) {
          final planet = widget.astronomyEngine.getPlanetById(planetId);
          if (planet != null) widget.onTrackPlanet(planet);
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Planet timings',
          style: TextStyle(
            color: AstroTrackColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          decoration: BoxDecoration(
            color: AstroTrackColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AstroTrackColors.hairline,
              width: 0.75,
            ),
          ),
          child: Text(
            _visibilityError ??
                (_visibilityLoading
                    ? 'Calculating 24-hour planet timings…'
                    : 'Preparing 24-hour planet timings…'),
            style: const TextStyle(
              color: AstroTrackColors.textMuted,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isActive) {
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: SizedBox.shrink(),
      );
    }

    final targets = _targets();
    final positions = _currentPositions(targets);
    final key = _forecastKey(targets);
    _scheduleForecasts(targets, key);
    _scheduleVisibilityTimings();
    final forecastReady = _forecastCacheKey == key;
    final forecasts = forecastReady
        ? _forecastCache
        : const <_TargetForecast>[];
    final visibleCount = targets
        .where((target) => (positions[target.id]?.altitude ?? -90) >= 0)
        .length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 116),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 4),
              Text(
                '${widget.astronomyEngine.location.name}  ·  $visibleCount objects up now',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AstroTrackColors.textMuted,
                  fontSize: 12.5,
                  fontFeatures: AstroTrackType.tabular,
                ),
              ),
              const SizedBox(height: 16),
              ObservatoryReveal(
                delay: const Duration(milliseconds: 20),
                child: _buildTwinStatusStrip(),
              ),
              const SizedBox(height: 22),
              ObservatoryReveal(
                delay: const Duration(milliseconds: 60),
                child: _buildPlanetTimingsSection(),
              ),
              const SizedBox(height: 22),
              ObservatoryReveal(
                delay: const Duration(milliseconds: 100),
                child: _buildPlannerSection(
                  forecasts,
                  positions,
                  forecastReady,
                ),
              ),
              const SizedBox(height: 18),
              _buildMoreDetailsToggle(),
              AnimatedCrossFade(
                duration: const Duration(milliseconds: 220),
                crossFadeState: _showMoreDetails
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                firstChild: const SizedBox.shrink(),
                secondChild: Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildMovementSection(
                        forecasts,
                        positions,
                        forecastReady,
                      ),
                      const SizedBox(height: 22),
                      _buildComingUpSection(
                        forecasts,
                        positions,
                        forecastReady,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMoreDetailsToggle() {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _showMoreDetails = !_showMoreDetails),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AstroTrackColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'More sky details',
                style: TextStyle(
                  color: AstroTrackColors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              _showMoreDetails ? 'Hide' : 'Movement & rising',
              style: const TextStyle(
                color: AstroTrackColors.textMuted,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              _showMoreDetails
                  ? Icons.keyboard_arrow_up
                  : Icons.keyboard_arrow_down,
              color: AstroTrackColors.textMuted,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTwinStatusStrip() {
    final engine = widget.astronomyEngine;
    final sunAlt = engine.planetPositions['SUN']?.altitude ?? -90.0;
    final moon = engine.getPlanetById('MOON');
    final moonPct = moon != null
        ? (moon.illuminatedFraction * 100.0).round()
        : 0;
    final moonPhase = moon?.phaseName.toUpperCase() ?? 'MOON';

    final isDark = sunAlt <= -6.0;
    final sunLabel = isDark
        ? 'DARK SKY'
        : (sunAlt <= 0.0 ? 'TWILIGHT' : 'DAYLIGHT');
    // Normalized Sun altitude (-18° to +18°) mapped across the bar.
    final barProgress = ((sunAlt + 18.0) / 36.0).clamp(0.0, 1.0);

    return Row(
      children: [
        // Left card: Dusk -> Dawn linear twilight gauge
        Expanded(
          child: Container(
            height: 82,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: AstroTrackColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AstroTrackColors.hairline,
                width: 0.75,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(sunLabel, style: AstroTrackType.eyebrow),
                    Text(
                      '${sunAlt >= 0 ? '+' : ''}${sunAlt.round()}°',
                      style: TextStyle(
                        color: isDark
                            ? AstroTrackColors.accent
                            : AstroTrackColors.amber,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AstroTrackType.tabular,
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  height: 10,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      return Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(
                            height: 4,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(2),
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFF1A2230),
                                  Color(0xFF477294),
                                  Color(0xFF8AC6E0),
                                  Color(0xFF1A2230),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            left: (barProgress * (w - 3)).clamp(0.0, w - 3),
                            child: Container(
                              width: 3,
                              height: 10,
                              decoration: BoxDecoration(
                                color: AstroTrackColors.amber,
                                borderRadius: BorderRadius.circular(1.5),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'DUSK',
                      style: TextStyle(
                        color: AstroTrackColors.textMuted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      'DAWN',
                      style: TextStyle(
                        color: AstroTrackColors.textMuted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        // Right card: Moon illumination hero numeral
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: moon == null ? null : () => widget.onTrackPlanet(moon),
            child: Container(
              height: 82,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AstroTrackColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AstroTrackColors.hairline,
                  width: 0.75,
                ),
              ),
              child: Row(
                children: [
                  const PlanetThumbnail(planetType: PlanetType.moon, size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$moonPct%',
                          style: const TextStyle(
                            color: AstroTrackColors.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            height: 1.0,
                            fontFeatures: AstroTrackType.tabular,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          moonPhase,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AstroTrackColors.textMuted,
                            fontSize: 9.0,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const Expanded(
          child: Text('Tonight', style: AstroTrackType.display),
        ),
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AstroTrackColors.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
          ),
          child: IconButton(
            tooltip: 'Settings',
            padding: EdgeInsets.zero,
            onPressed: widget.onOpenDrawer,
            icon: const Icon(
              Icons.settings_outlined,
              color: AstroTrackColors.textPrimary,
              size: 19,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMovementSection(
    List<_TargetForecast> forecasts,
    Map<String, SkyPosition> positions,
    bool forecastReady,
  ) {
    final moving = <_MovementItem>[];
    for (final forecast in forecasts) {
      final current = positions[forecast.target.id];
      final later = forecast.altitudeAt(3);
      if (current == null || later == null || current.altitude < 0) continue;
      moving.add(_MovementItem(forecast, current, later - current.altitude));
    }
    moving.sort((a, b) => b.change.abs().compareTo(a.change.abs()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(
          'What’s moving',
          'Altitude change over the next 30 minutes',
        ),
        const SizedBox(height: 10),
        if (!forecastReady)
          _forecastStatus()
        else if (moving.isEmpty)
          _emptyMessage(
            'Nothing is above the horizon right now. Check what reaches useful height next.',
            actionLabel: 'Open sky map',
            onAction: widget.onOpenSkyMap,
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: AstroTrackColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AstroTrackColors.hairline,
                width: 0.75,
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < moving.take(4).length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 0.6,
                      color: AstroTrackColors.hairline,
                    ),
                  () {
                    final item = moving[i];
                    final trend = item.change > 0.6
                        ? 'Climbing'
                        : item.change < -0.6
                        ? 'Setting'
                        : 'Near peak';
                    final arrow = item.change > 0.6
                        ? '↗ '
                        : item.change < -0.6
                        ? '↘ '
                        : '';
                    final signedChange = item.change >= 0 ? '+' : '−';
                    final color = item.change > 0.6
                        ? AstroTrackColors.accent
                        : item.change < -0.6
                        ? AstroTrackColors.warm
                        : AstroTrackColors.textMuted;
                    return _targetRow(
                      item.forecast.target,
                      onTap: () => _openTarget(item.forecast.target),
                      detail:
                          '${item.current.altitude.toStringAsFixed(0)}° now  →  ${item.laterAltitude.toStringAsFixed(0)}° in 30 min',
                      trailing: Semantics(
                        label:
                            '$trend ${item.change.abs().toStringAsFixed(0)} degrees in 30 minutes',
                        child: Text(
                          '$arrow$signedChange${item.change.abs().toStringAsFixed(0)}°',
                          style: TextStyle(
                            color: color,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    );
                  }(),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildComingUpSection(
    List<_TargetForecast> forecasts,
    Map<String, SkyPosition> positions,
    bool forecastReady,
  ) {
    final upcoming = <_UpcomingTarget>[];
    for (final forecast in forecasts) {
      final currentAltitude = positions[forecast.target.id]?.altitude;
      if (currentAltitude == null || currentAltitude >= _usefulAltitude) {
        continue;
      }
      for (var step = 1; step <= _forecastSteps; step++) {
        final altitude = forecast.altitudeAt(step);
        if (altitude != null && altitude >= _usefulAltitude) {
          upcoming.add(
            _UpcomingTarget(
              forecast.target,
              step,
              altitude,
              _forecastStart!.add(Duration(minutes: step * _sampleMinutes)),
            ),
          );
          break;
        }
      }
    }
    upcoming.sort((a, b) => a.step.compareTo(b.step));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(
          'Coming up',
          'Bright targets reaching a useful viewing height',
        ),
        const SizedBox(height: 10),
        if (!forecastReady)
          _forecastStatus()
        else if (upcoming.isEmpty)
          _emptyMessage(
            'No bright target reaches 20° altitude in the next three hours.',
            actionLabel: 'Browse the sky',
            onAction: widget.onOpenSkyMap,
          )
        else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: AstroTrackColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AstroTrackColors.hairline,
                width: 0.75,
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < upcoming.take(4).length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 0.6,
                      color: AstroTrackColors.hairline,
                    ),
                  _targetRow(
                    upcoming[i].target,
                    onTap: () => _openTarget(upcoming[i].target),
                    detail: 'Reaches 20° around ${_timeLabel(upcoming[i].at)}',
                    trailing: Text(
                      '${upcoming[i].altitude.toStringAsFixed(0)}°',
                      style: const TextStyle(
                        color: AstroTrackColors.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Estimated from current catalogue positions.',
            style: TextStyle(
              color: AstroTrackColors.textMuted,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPlannerSection(
    List<_TargetForecast> forecasts,
    Map<String, SkyPosition> positions,
    bool forecastReady,
  ) {
    final durationSteps = (_sessionMinutes / _sampleMinutes).round();
    final endTime = widget.astronomyEngine.time.utcDateTime.add(
      Duration(minutes: _sessionMinutes),
    );
    final plans = <_SessionCandidate>[];

    for (final forecast in forecasts) {
      final currentAltitude = positions[forecast.target.id]?.altitude;
      if (currentAltitude == null) continue;
      final altitudes = <double>[currentAltitude];
      for (var step = 1; step <= durationSteps; step++) {
        final altitude = forecast.altitudeAt(step);
        if (altitude != null) altitudes.add(altitude);
      }
      if (altitudes.length < 2) continue;
      plans.add(
        _SessionCandidate(
          forecast.target,
          altitudes.reduce((a, b) => a < b ? a : b),
          altitudes.reduce((a, b) => a > b ? a : b),
        ),
      );
    }
    plans.sort((a, b) {
      final aStatus = a.lowestAltitude >= _usefulAltitude ? 0 : 1;
      final bStatus = b.lowestAltitude >= _usefulAltitude ? 0 : 1;
      final byUsability = aStatus.compareTo(bStatus);
      if (byUsability != 0) return byUsability;
      return b.lowestAltitude.compareTo(a.lowestAltitude);
    });

    final chosen = plans
        .map((candidate) => candidate.target)
        .where((target) => _plannedTargetIds.contains(target.id))
        .toList();
    final firstChosen = chosen.isEmpty ? null : chosen.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeading(
          'Session planner',
          'Pick a few easy targets for tonight.',
        ),
        const SizedBox(height: 12),
        Container(
          height: 38,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: AstroTrackColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
          ),
          child: Row(
            children: _sessionDurations.map((minutes) {
              final selected = minutes == _sessionMinutes;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _sessionMinutes = minutes),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: selected
                          ? AstroTrackColors.action
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(7.5),
                    ),
                    child: Center(
                      child: Text(
                        '$minutes min',
                        style: TextStyle(
                          color: selected
                              ? AstroTrackColors.background
                              : AstroTrackColors.textMuted,
                          fontSize: 12,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontFeatures: AstroTrackType.tabular,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                '${chosen.length} ${chosen.length == 1 ? 'target' : 'targets'}  ·  Ends ${_timeLabel(endTime)}',
                style: const TextStyle(
                  color: AstroTrackColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            if (chosen.isNotEmpty)
              TextButton(
                onPressed: () => setState(_plannedTargetIds.clear),
                child: const Text('Clear'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (!forecastReady)
          _forecastStatus()
        else if (plans.isEmpty)
          _emptyMessage(
            'The catalogue has no bright targets for this observing window.',
            actionLabel: 'Open sky map',
            onAction: widget.onOpenSkyMap,
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: AstroTrackColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AstroTrackColors.hairline,
                width: 0.75,
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < plans.take(4).length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 0.6,
                      color: AstroTrackColors.hairline,
                    ),
                  () {
                    final candidate = plans[i];
                    final isPlanned =
                        _plannedTargetIds.contains(candidate.target.id);
                    final staysHigh =
                        candidate.lowestAltitude >= _usefulAltitude;
                    final detail = staysHigh
                        ? 'Good viewing all session'
                        : candidate.highestAltitude >= _usefulAltitude
                        ? 'Good for part of your session'
                        : 'Low in the sky right now';
                    return _targetRow(
                      candidate.target,
                      onTap: () => _togglePlannedTarget(candidate.target),
                      detail: detail,
                      trailing: Checkbox(
                        value: isPlanned,
                        onChanged: (_) =>
                            _togglePlannedTarget(candidate.target),
                        activeColor: AstroTrackColors.action,
                        checkColor: AstroTrackColors.background,
                        side: const BorderSide(color: AstroTrackColors.line),
                        visualDensity: VisualDensity.compact,
                      ),
                    );
                  }(),
                ],
              ],
            ),
          ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: firstChosen == null
                ? widget.onOpenSkyMap
                : () => _openTarget(firstChosen),
            child: Text(
              firstChosen == null ? 'Open sky map' : 'Begin Observing',
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeading(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AstroTrackColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: const TextStyle(
            color: AstroTrackColors.textSecondary,
            fontSize: 12,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  Widget _targetRow(
    _ObservingTarget target, {
    required VoidCallback onTap,
    required String detail,
    required Widget trailing,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            _targetMarker(target),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    target.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AstroTrackColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AstroTrackColors.textSecondary,
                      fontSize: 11,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            trailing,
          ],
        ),
      ),
    );
  }

  Widget _targetMarker(_ObservingTarget target) {
    if (target.planet case final planet?) {
      return PlanetIcon(planet: planet, size: 34);
    }
    return StarGlyphIcon(
      color: target.star!.color,
      apparentMagnitude: target.star!.apparentMagnitude,
      size: 34,
    );
  }

  Widget _forecastStatus() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        _forecastError ??
            (_forecastLoading
                ? 'Calculating local sky windows…'
                : 'Preparing local sky windows…'),
        style: TextStyle(
          color: _forecastError == null
              ? AstroTrackColors.textMuted
              : AstroTrackColors.textSecondary,
          fontSize: 12,
        ),
      ),
    );
  }

  Widget _emptyMessage(
    String message, {
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: const TextStyle(
              color: AstroTrackColors.textSecondary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }

  void _togglePlannedTarget(_ObservingTarget target) {
    setState(() {
      if (_plannedTargetIds.contains(target.id)) {
        _plannedTargetIds.remove(target.id);
      } else {
        _plannedTargetIds.add(target.id);
      }
    });
  }

  void _openTarget(_ObservingTarget target) {
    if (target.planet case final planet?) {
      widget.onTrackPlanet(planet);
    } else if (target.star case final star?) {
      if (widget.onTrackStar != null) {
        widget.onTrackStar!(star);
      } else {
        widget.onOpenSkyMap();
      }
    }
  }

  String _timeLabel(DateTime time) =>
      TimeOfDay.fromDateTime(time.toLocal()).format(context);
}

class _ObservingTarget {
  final Planet? planet;
  final Star? star;

  const _ObservingTarget.forPlanet(Planet value) : planet = value, star = null;

  const _ObservingTarget.forStar(Star value) : planet = null, star = value;

  String get id => planet?.id ?? star!.id;
  String get name => planet?.name ?? star!.displayName;
}

class _TargetForecast {
  final _ObservingTarget target;
  final List<double?> altitudes;

  const _TargetForecast(this.target, this.altitudes);

  double? altitudeAt(int step) =>
      step >= 0 && step < altitudes.length ? altitudes[step] : null;
}

class _MovementItem {
  final _TargetForecast forecast;
  final SkyPosition current;
  final double change;

  const _MovementItem(this.forecast, this.current, this.change);

  double get laterAltitude => current.altitude + change;
}

class _UpcomingTarget {
  final _ObservingTarget target;
  final int step;
  final double altitude;
  final DateTime at;

  const _UpcomingTarget(this.target, this.step, this.altitude, this.at);
}

class _SessionCandidate {
  final _ObservingTarget target;
  final double lowestAltitude;
  final double highestAltitude;

  const _SessionCandidate(
    this.target,
    this.lowestAltitude,
    this.highestAltitude,
  );
}

/// Runs the comparatively expensive time samples in a background isolate.
List<Map<String, Object?>> _calculateForecasts(Map<String, Object?> payload) {
  final targets = (payload['targets'] as List)
      .map((value) => Map<String, Object?>.from(value as Map))
      .toList(growable: false);
  final location = ObserverLocation(
    latitude: (payload['latitude'] as num).toDouble(),
    longitude: (payload['longitude'] as num).toDouble(),
    altitudeMeters: (payload['altitudeMeters'] as num).toDouble(),
    name: 'Forecast location',
  );
  final start = DateTime.fromMillisecondsSinceEpoch(
    payload['utcMillis'] as int,
    isUtc: true,
  );
  final altitudes = <String, List<double?>>{
    for (final target in targets)
      target['id'] as String: List<double?>.filled(
        _SolarSystemHomeScreenState._forecastSteps + 1,
        null,
      ),
  };

  for (
    var step = 0;
    step <= _SolarSystemHomeScreenState._forecastSteps;
    step++
  ) {
    final time = start.add(
      Duration(minutes: step * _SolarSystemHomeScreenState._sampleMinutes),
    );
    final engine = AstronomyEngine(
      location: location,
      time: ObservationTime.manual(time),
    );
    try {
      for (final target in targets) {
        final id = target['id'] as String;
        final SkyPosition? position;
        if (target['isPlanet'] == true) {
          position = engine.solarSystemPositions[id];
        } else {
          position = engine.computeStarPosition(
            Star(
              id: id,
              rightAscension: (target['rightAscension'] as num).toDouble(),
              declination: (target['declination'] as num).toDouble(),
              apparentMagnitude: (target['magnitude'] as num).toDouble(),
              coordinateEpoch: (target['coordinateEpoch'] as num).toDouble(),
              properMotionRaMasYr: (target['properMotionRa'] as num?)
                  ?.toDouble(),
              properMotionDecMasYr: (target['properMotionDec'] as num?)
                  ?.toDouble(),
            ),
          );
        }
        if (position != null) altitudes[id]![step] = position.altitude;
      }
    } finally {
      engine.dispose();
    }
  }

  return [
    for (final target in targets)
      {'id': target['id'] as String, 'altitudes': altitudes[target['id']]!},
  ];
}
