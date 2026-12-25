import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../astronomy/astronomy_engine.dart';
import '../astronomy/celestial_details_helper.dart';
import '../astronomy/planet_visibility.dart';
import '../models/constellation.dart';
import '../models/deep_sky_object.dart';
import '../models/planet.dart';
import '../models/sky_position.dart';
import '../models/star.dart';
import '../rendering/star_rendering_style.dart';
import '../services/planet_data_service.dart';
import '../widgets/celestial_icons.dart';
import '../widgets/constellation_thumbnail.dart';
import '../widgets/observatory_motion.dart';
import '../widgets/planet_visibility_timeline.dart';

/// Full astrophysical breakdown, observing guidance, and 24-hour visibility
/// timing for any Solar System body, star, nebula/deep-sky object, or
/// constellation.
class StarDetailsScreen extends StatefulWidget {
  final Star? star;
  final Planet? planet;
  final DeepSkyObject? deepSkyObject;
  final Constellation? constellation;
  final AstronomyEngine astronomyEngine;
  final StarRenderingStyle style;
  final void Function(Planet planet)? onTrackPlanet;

  const StarDetailsScreen({
    super.key,
    this.star,
    this.planet,
    this.deepSkyObject,
    this.constellation,
    required this.astronomyEngine,
    required this.style,
    this.onTrackPlanet,
  }) : assert(
         star != null ||
             planet != null ||
             deepSkyObject != null ||
             constellation != null,
         'One of star, planet, deepSkyObject, or constellation must be provided',
       );

  @override
  State<StarDetailsScreen> createState() => _StarDetailsScreenState();
}

class _StarDetailsScreenState extends State<StarDetailsScreen> {
  PlanetVisibilitySchedule? _visibilitySchedule;

  @override
  void initState() {
    super.initState();
    final planet = widget.planet;
    if (planet != null) {
      if (!planet.isSun && planet.type != PlanetType.earth) {
        final engine = widget.astronomyEngine;
        final loc = engine.location;
        final args = <String, Object?>{
          'startMs': engine.time.utcDateTime.millisecondsSinceEpoch,
          'latitude': loc.latitude,
          'longitude': loc.longitude,
          'altitudeMeters': loc.altitudeMeters,
          'locationName': loc.name,
          'durationMinutes': 24 * 60,
          'sampleMinutes': 10,
          'applyRefraction': engine.applyRefraction,
          'onlyPlanetId': planet.id,
        };
        compute<Map<String, Object?>, Map<String, Object?>>(
              PlanetVisibilityCalculator.computeSerialized,
              args,
              debugLabel: 'planet detail visibility',
            )
            .then((serialized) {
              if (!mounted) return;
              setState(() {
                _visibilitySchedule = PlanetVisibilitySchedule.fromJson(
                  serialized,
                );
              });
            })
            .catchError((_) {});
      }
    } else if (widget.star != null) {
      final s = widget.star!;
      _visibilitySchedule = FixedTargetVisibilityCalculator.computeSchedule(
        id: s.id,
        name: s.displayName,
        rightAscensionDeg: s.rightAscension,
        declinationDeg: s.declination,
        apparentMagnitude: s.apparentMagnitude,
        engine: widget.astronomyEngine,
      );
    } else if (widget.deepSkyObject != null) {
      final d = widget.deepSkyObject!;
      _visibilitySchedule = FixedTargetVisibilityCalculator.computeSchedule(
        id: d.id,
        name: d.name,
        rightAscensionDeg: d.rightAscension,
        declinationDeg: d.declination,
        apparentMagnitude: d.apparentMagnitude ?? 8.0,
        engine: widget.astronomyEngine,
        symbol: '◌',
      );
    } else if (widget.constellation != null) {
      final c = widget.constellation!;
      _visibilitySchedule = FixedTargetVisibilityCalculator.computeSchedule(
        id: c.id,
        name: c.name,
        rightAscensionDeg: c.centerRa,
        declinationDeg: c.centerDec,
        apparentMagnitude: 2.0,
        engine: widget.astronomyEngine,
        symbol: '✧',
      );
    }
  }

  String _formatRa(double raDeg) {
    final hoursTotal = raDeg / 15.0;
    final h = hoursTotal.floor();
    final m = ((hoursTotal - h) * 60.0).floor();
    final s = ((((hoursTotal - h) * 60.0) - m) * 60.0).toStringAsFixed(2);
    return '${h}h ${m}m ${s}s (${raDeg.toStringAsFixed(4)}°)';
  }

  String _formatDec(double decDeg) {
    final sign = decDeg >= 0 ? '+' : '-';
    final abs = decDeg.abs();
    final d = abs.floor();
    final m = ((abs - d) * 60.0).floor();
    final s = ((((abs - d) * 60.0) - m) * 60.0).toStringAsFixed(2);
    return '$sign$d° $m\' $s" (${decDeg.toStringAsFixed(4)}°)';
  }

  @override
  Widget build(BuildContext context) {
    const bgColor = AstroTrackColors.background;
    const cardBg = AstroTrackColors.surface;
    const borderColor = AstroTrackColors.hairline;
    const textPrimary = AstroTrackColors.textPrimary;
    const textSecondary = AstroTrackColors.textMuted;
    const accentCyan = AstroTrackColors.accent;

    final isPlanet = widget.planet != null;
    final isStar = widget.star != null;
    final isDeepSky = widget.deepSkyObject != null;
    final isConstellation = widget.constellation != null;

    final String displayName;
    final String subtitle;
    final double raDeg;
    final double decDeg;
    final SkyPosition pos;
    final CelestialObservingDetails? observing;

    if (isPlanet) {
      final p = widget.planet!;
      displayName = p.name;
      subtitle = '${p.symbol}  •  ${p.phaseName}';
      raDeg = p.rightAscension;
      decDeg = p.declination;
      pos =
          widget.astronomyEngine.solarSystemPositions[p.id] ??
          widget.astronomyEngine.equatorialToHorizontal(raDeg, decDeg);
      observing = null;
    } else if (isDeepSky) {
      final d = widget.deepSkyObject!;
      displayName = d.name;
      subtitle = '${d.catalogueName}  •  ${d.objectType}';
      raDeg = d.rightAscension;
      decDeg = d.declination;
      pos = widget.astronomyEngine.equatorialToHorizontal(raDeg, decDeg);
      observing = CelestialDetailsHelper.forDeepSky(d);
    } else if (isConstellation) {
      final c = widget.constellation!;
      displayName = c.name;
      subtitle = '${c.englishName}  •  IAU ${c.id}';
      raDeg = c.centerRa;
      decDeg = c.centerDec;
      pos = widget.astronomyEngine.equatorialToHorizontal(raDeg, decDeg);
      observing = CelestialDetailsHelper.forConstellation(c);
    } else {
      final s = widget.star!;
      displayName = s.displayName;
      subtitle =
          '${s.id}${s.bayerDesignation != null && s.commonName != null ? " • ${s.bayerDesignation}" : ""} • ${s.constellationId ?? "Deep sky field"}';
      raDeg = s.rightAscension;
      decDeg = s.declination;
      pos = widget.astronomyEngine.computeStarPosition(s);
      observing = CelestialDetailsHelper.forStar(s);
    }

    final hasPhysicalSpecs =
        isPlanet &&
        PlanetDataService.specs.containsKey(widget.planet!.name.toLowerCase());
    final specs = hasPhysicalSpecs
        ? PlanetDataService.getSpecs(widget.planet!.name)
        : null;

    final showVisibilitySection = !isPlanet || !widget.planet!.isSun;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: textPrimary,
            size: 20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8.0),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Center(child: _buildHero(isPlanet, isDeepSky, isConstellation)),
            const SizedBox(height: 22),

            Text(
              displayName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: textPrimary,
                fontSize: 30.0,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 5.0),
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: accentCyan,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),

            if (showVisibilitySection) ...[
              const SizedBox(height: 14),
              if (_visibilitySchedule != null &&
                  _visibilitySchedule!.planets.isNotEmpty)
                PlanetLiveVisibilityBanner(
                  window: _visibilitySchedule!.planets.first,
                  schedule: _visibilitySchedule!,
                )
              else
                const Text(
                  'Calculating visibility timing…',
                  style: TextStyle(
                    color: AstroTrackColors.textMuted,
                    fontSize: 11.5,
                  ),
                ),
            ],

            const SizedBox(height: 22),

            ObservatoryReveal(
              delay: const Duration(milliseconds: 50),
              child: isPlanet && specs != null
                  ? _buildCosmicStatsGrid(specs)
                  : (isPlanet
                        ? _buildAdditionalBodyStats(widget.planet!)
                        : (isDeepSky
                              ? _buildDeepSkyStatsGrid(
                                  widget.deepSkyObject!,
                                  observing!,
                                )
                              : (isConstellation
                                    ? _buildConstellationStatsGrid(
                                        widget.constellation!,
                                        observing!,
                                      )
                                    : _buildStarStatsGrid(
                                        widget.star!,
                                        observing!,
                                      )))),
            ),

            const SizedBox(height: 18),

            // Overview & Observing Guide
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18.0),
              decoration: BoxDecoration(
                color: cardBg.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(18.0),
                border: Border.all(color: borderColor, width: 0.75),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Overview',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 16.0,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _overviewText(specs, observing),
                    style: const TextStyle(
                      color: textSecondary,
                      fontSize: 13.5,
                      height: 1.5,
                    ),
                  ),
                  if (specs != null || observing != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1.5),
                          child: Icon(
                            Icons.lightbulb_outline,
                            color: accentCyan,
                            size: 16,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            specs?.funFact ?? observing!.observingTip,
                            style: const TextStyle(
                              color: AstroTrackColors.textSecondary,
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            // Rich astrophysical / observing details card for non-planets
            if (observing != null) ...[
              const SizedBox(height: 18),
              _buildObservingDetailsCard(observing),
            ],

            // Constellation banner for stars & deep-sky objects
            if ((isStar && widget.star!.constellationId != null) ||
                (isDeepSky && widget.deepSkyObject!.constellation != null)) ...[
              const SizedBox(height: 18),
              _buildConstellationBanner(
                isStar
                    ? widget.star!.constellationId!
                    : widget.deepSkyObject!.constellation!,
              ),
            ],

            // 24-hour visibility timings card for ALL objects except Sun
            if (showVisibilitySection &&
                _visibilitySchedule != null &&
                _visibilitySchedule!.planets.isNotEmpty) ...[
              const SizedBox(height: 18),
              PlanetVisibilityDetailCard(
                window: _visibilitySchedule!.planets.first,
                schedule: _visibilitySchedule!,
              ),
            ],

            const SizedBox(height: 18),

            // Real-Time Sky Coordinates Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18.0),
              decoration: BoxDecoration(
                color: cardBg.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(18.0),
                border: Border.all(color: borderColor, width: 0.75),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Real-Time Sky Coordinates',
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 15.0,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _coordRow(
                    'Altitude',
                    '${pos.altitude.toStringAsFixed(1)}° (${pos.isVisible ? "Visible" : "Below Horizon"})',
                  ),
                  const Divider(color: Color(0x335A5065)),
                  _coordRow('Azimuth', '${pos.azimuth.toStringAsFixed(1)}°'),
                  const Divider(color: Color(0x335A5065)),
                  _coordRow('Right Ascension', _formatRa(raDeg)),
                  const Divider(color: Color(0x335A5065)),
                  _coordRow('Declination', _formatDec(decDeg)),
                  if (isDeepSky) ...[
                    const Divider(color: Color(0x335A5065)),
                    _coordRow('Source', widget.deepSkyObject!.source),
                  ] else if (isStar && widget.star!.catalogueSource != null) ...[
                    const Divider(color: Color(0x335A5065)),
                    _coordRow('Source', widget.star!.catalogueSource!),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 28),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  if (isPlanet && widget.onTrackPlanet != null) {
                    widget.onTrackPlanet!(widget.planet!);
                  }
                  Navigator.pop(context, true);
                },
                icon: const Icon(Icons.explore_outlined),
                label: Text(
                  isPlanet
                      ? 'Visit ${widget.planet!.name}'
                      : 'Track in Sky Map',
                ),
              ),
            ),

            const SizedBox(height: 36),
          ],
        ),
      ),
    );
  }

  Widget _buildHero(bool isPlanet, bool isDeepSky, bool isConstellation) {
    if (isPlanet) {
      return PlanetIcon(planet: widget.planet!, size: 180);
    }
    if (isConstellation) {
      return ConstellationThumbnail(
        constellationIdOrName: widget.constellation!.id,
        size: 164,
        borderRadius: BorderRadius.circular(24),
      );
    }
    if (isDeepSky) {
      final isDark = widget.deepSkyObject!.objectType.toLowerCase().contains(
        'dark',
      );
      final tint = isDark
          ? const Color(0xFF9EB0C1)
          : const Color(0xFFFFCA80);
      return Container(
        width: 152,
        height: 152,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              tint.withValues(alpha: 0.36),
              tint.withValues(alpha: 0.09),
              Colors.transparent,
            ],
            stops: const [0.0, 0.56, 1.0],
          ),
        ),
        child: Center(
          child: Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tint.withValues(alpha: 0.14),
              border: Border.all(
                color: tint.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.blur_on, size: 46, color: tint),
          ),
        ),
      );
    }
    return Container(
      width: 152,
      height: 152,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            widget.star!.color.withValues(alpha: 0.38),
            widget.star!.color.withValues(alpha: 0.08),
            Colors.transparent,
          ],
          stops: const [0.0, 0.52, 1.0],
        ),
      ),
      child: Center(
        child: StarGlyphIcon(
          color: widget.star!.color,
          apparentMagnitude: widget.star!.apparentMagnitude,
          size: 96,
        ),
      ),
    );
  }

  String _overviewText(
    PlanetPhysicalSpecs? specs,
    CelestialObservingDetails? observing,
  ) {
    if (specs != null) return specs.description;
    if (widget.planet != null) {
      final p = widget.planet!;
      return p.description ??
          '${p.type.name} in the Solar System; current apparent magnitude ${p.apparentMagnitude.toStringAsFixed(2)}.';
    }
    if (widget.deepSkyObject != null) {
      final d = widget.deepSkyObject!;
      final extra = [
        if (d.distanceLightYears != null)
          'Located roughly ${_formatDistanceLy(d.distanceLightYears!)} from Earth.',
        if (d.constellation != null) 'Found in constellation ${d.constellation}.',
      ].join(' ');
      return '${d.description}${extra.isEmpty ? '' : ' $extra'}';
    }
    if (widget.constellation != null) {
      final c = widget.constellation!;
      return '${c.name} ("${c.englishName}") is an official IAU constellation mapped with ${c.lines.length} outline segments. Best seen from dark to suburban skies during ${observing?.bestSeason ?? "its seasonal transit"}.';
    }
    final s = widget.star!;
    if (s.description != null && s.description!.trim().isNotEmpty) {
      return s.description!;
    }
    final parts = <String>[
      observing?.typeSummary ?? 'Catalogue star',
      if (s.constellationId != null) 'in constellation ${s.constellationId}',
      'at apparent magnitude ${s.apparentMagnitude.toStringAsFixed(2)}',
      if (s.distanceLy != null)
        'about ${_formatDistanceLy(s.distanceLy!)} from Earth',
    ];
    return '${parts.join(', ')}.';
  }

  String _formatDistanceLy(double ly) {
    if (ly >= 1e6) return '${(ly / 1e6).toStringAsFixed(2)}M ly';
    if (ly >= 1e3) return '${(ly / 1e3).toStringAsFixed(1)}k ly';
    return '${ly.toStringAsFixed(1)} ly';
  }

  Widget _buildObservingDetailsCard(CelestialObservingDetails details) {
    final star = widget.star;
    final dso = widget.deepSkyObject;
    final aliases = dso?.aliases ?? star?.aliases ?? const <String>[];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18.0),
      decoration: BoxDecoration(
        color: AstroTrackColors.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(18.0),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Observing & Physical Details',
            style: TextStyle(
              color: AstroTrackColors.textPrimary,
              fontSize: 15.0,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          _coordRow('Equipment', details.equipmentLabel),
          const Divider(color: Color(0x335A5065)),
          _coordRow('Sky condition', details.skyCondition),
          const Divider(color: Color(0x335A5065)),
          _coordRow('Best evening season', details.bestSeason),
          if (details.estimatedTempKelvin != null) ...[
            const Divider(color: Color(0x335A5065)),
            _coordRow(
              'Est. surface temp',
              '~${details.estimatedTempKelvin} K',
            ),
          ],
          if (details.absoluteMagnitude != null) ...[
            const Divider(color: Color(0x335A5065)),
            _coordRow(
              'Absolute magnitude',
              details.absoluteMagnitude!.toStringAsFixed(2),
            ),
          ],
          if (details.properMotionTotalMasYr != null) ...[
            const Divider(color: Color(0x335A5065)),
            _coordRow(
              'Proper motion',
              '${details.properMotionTotalMasYr!.toStringAsFixed(1)} mas/yr',
            ),
          ],
          if (star?.parallaxMas != null) ...[
            const Divider(color: Color(0x335A5065)),
            _coordRow(
              'Parallax',
              '${star!.parallaxMas!.toStringAsFixed(2)} mas',
            ),
          ],
          if (star?.colorIndexBv != null) ...[
            const Divider(color: Color(0x335A5065)),
            _coordRow(
              'B–V color index',
              star!.colorIndexBv!.toStringAsFixed(2),
            ),
          ],
          if (dso?.angularSizeMajorArcminutes != null) ...[
            const Divider(color: Color(0x335A5065)),
            _coordRow(
              'Angular size',
              dso!.angularSizeMinorArcminutes != null
                  ? '${dso.angularSizeMajorArcminutes!.toStringAsFixed(1)}′ × ${dso.angularSizeMinorArcminutes!.toStringAsFixed(1)}′'
                  : '${dso.angularSizeMajorArcminutes!.toStringAsFixed(1)}′',
            ),
          ],
          if (aliases.isNotEmpty) ...[
            const Divider(color: Color(0x335A5065)),
            _coordRow(
              'Also known as',
              aliases.take(4).join(', '),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConstellationBanner(String constellationId) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: AstroTrackColors.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(18.0),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Row(
        children: [
          ConstellationThumbnail(
            constellationIdOrName: constellationId,
            size: 64,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Constellation Pattern',
                  style: TextStyle(
                    color: AstroTrackColors.accent,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  constellationId,
                  style: const TextStyle(
                    color: AstroTrackColors.textPrimary,
                    fontSize: 18.0,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Celestial IAU constellation mapping',
                  style: TextStyle(
                    color: AstroTrackColors.textMuted,
                    fontSize: 12.0,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCosmicStatsGrid(PlanetPhysicalSpecs specs) {
    return Container(
      decoration: BoxDecoration(
        color: AstroTrackColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _specCell(specs.mass, 'Mass · 10²⁴ kg')),
              _vHairline(),
              Expanded(child: _specCell(specs.gravity, 'Gravity · m/s²')),
              _vHairline(),
              Expanded(child: _specCell(specs.dayHours, 'Day · hr')),
            ],
          ),
          const Divider(
            height: 1,
            thickness: 0.6,
            color: AstroTrackColors.hairline,
          ),
          Row(
            children: [
              Expanded(child: _specCell(specs.escVelocity, 'Escape · km/s')),
              _vHairline(),
              Expanded(child: _specCell('${specs.meanTemp}°C', 'Mean temp')),
              _vHairline(),
              Expanded(
                child: _specCell(specs.distanceFromSun, 'Sun · 10⁶ km'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _vHairline() => Container(
    width: 0.6,
    height: 60,
    color: AstroTrackColors.hairline,
  );

  Widget _specCell(String value, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14.0, horizontal: 8.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: AstroTrackColors.textPrimary,
              fontSize: 15.5,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: const TextStyle(
              color: AstroTrackColors.textMuted,
              fontSize: 10.5,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildAdditionalBodyStats(Planet body) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AstroTrackColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AstroTrackColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Current ephemeris',
            style: TextStyle(
              color: AstroTrackColors.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          _coordRow('Object type', body.type.name),
          _coordRow(
            'Apparent magnitude',
            body.apparentMagnitude.toStringAsFixed(2),
          ),
          _coordRow(
            'Distance from Earth',
            '${body.distanceAu.toStringAsFixed(3)} AU',
          ),
          if (body.ephemerisSource != null)
            _coordRow('Orbit source', body.ephemerisSource!),
        ],
      ),
    );
  }

  Widget _buildStarStatsGrid(Star star, CelestialObservingDetails observing) {
    return Container(
      decoration: BoxDecoration(
        color: AstroTrackColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _specCell(
                  star.apparentMagnitude.toStringAsFixed(2),
                  'Magnitude',
                ),
              ),
              _vHairline(),
              Expanded(
                child: _specCell(
                  star.spectralType ??
                      (observing.estimatedTempKelvin != null
                          ? '~${observing.estimatedTempKelvin}K'
                          : '—'),
                  star.spectralType != null ? 'Spectral type' : 'Est. temp',
                ),
              ),
            ],
          ),
          const Divider(
            height: 1,
            thickness: 0.6,
            color: AstroTrackColors.hairline,
          ),
          Row(
            children: [
              Expanded(
                child: _specCell(
                  star.distanceLy != null
                      ? _formatDistanceLy(star.distanceLy!)
                      : (star.constellationId ?? '—'),
                  star.distanceLy != null ? 'Distance' : 'Constellation',
                ),
              ),
              _vHairline(),
              Expanded(child: _specCell(observing.equipmentLabel, 'Optics')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeepSkyStatsGrid(
    DeepSkyObject dso,
    CelestialObservingDetails observing,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AstroTrackColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _specCell(
                  dso.apparentMagnitude?.toStringAsFixed(1) ?? '—',
                  'Magnitude',
                ),
              ),
              _vHairline(),
              Expanded(
                child: _specCell(
                  dso.angularSizeMajorArcminutes != null
                      ? '${dso.angularSizeMajorArcminutes!.toStringAsFixed(1)}′'
                      : '—',
                  'Angular size',
                ),
              ),
            ],
          ),
          const Divider(
            height: 1,
            thickness: 0.6,
            color: AstroTrackColors.hairline,
          ),
          Row(
            children: [
              Expanded(
                child: _specCell(
                  dso.distanceLightYears != null
                      ? _formatDistanceLy(dso.distanceLightYears!)
                      : (dso.constellation ?? '—'),
                  dso.distanceLightYears != null ? 'Distance' : 'Constellation',
                ),
              ),
              _vHairline(),
              Expanded(child: _specCell(observing.equipmentLabel, 'Optics')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConstellationStatsGrid(
    Constellation con,
    CelestialObservingDetails observing,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AstroTrackColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Row(
        children: [
          Expanded(child: _specCell(con.id, 'IAU code')),
          _vHairline(),
          Expanded(child: _specCell('${con.lines.length}', 'Line segments')),
          _vHairline(),
          Expanded(
            child: _specCell(
              observing.bestSeason.split('–').first.trim(),
              'Best month',
            ),
          ),
        ],
      ),
    );
  }

  Widget _coordRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AstroTrackColors.textMuted,
              fontSize: 13.0,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AstroTrackColors.textPrimary,
                fontSize: 13.0,
                fontWeight: FontWeight.w500,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
