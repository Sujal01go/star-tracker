import 'package:flutter/material.dart';
import '../app/theme.dart';
import '../models/constellation.dart';
import '../models/deep_sky_object.dart';
import '../models/planet.dart';
import '../models/sky_position.dart';
import '../models/star.dart';
import '../rendering/star_rendering_style.dart';
import '../services/constellation_asset_service.dart';
import '../services/planet_data_service.dart';
import '../widgets/celestial_icons.dart';
import 'constellation_thumbnail.dart';

/// Bottom card presenting selected star, planet, or constellation properties, physical astrometry, and local sky coordinates.
class StarInformationCard extends StatelessWidget {
  final Star? star;
  final Planet? planet;
  final Constellation? constellation;
  final DeepSkyObject? deepSkyObject;
  final SkyPosition? position;
  final String? visibilitySummary;
  final StarRenderingStyle style;
  final VoidCallback onCenterView;
  final VoidCallback onFullDetails;
  final VoidCallback onClose;

  const StarInformationCard({
    super.key,
    this.star,
    this.planet,
    this.constellation,
    this.deepSkyObject,
    required this.position,
    this.visibilitySummary,
    required this.style,
    required this.onCenterView,
    required this.onFullDetails,
    required this.onClose,
  }) : assert(
         star != null ||
             planet != null ||
             constellation != null ||
             deepSkyObject != null,
         'A celestial object must be provided',
       );

  String _formatRa(double raDeg) {
    final hoursTotal = raDeg / 15.0;
    final h = hoursTotal.floor();
    final m = ((hoursTotal - h) * 60.0).floor();
    final s = ((((hoursTotal - h) * 60.0) - m) * 60.0).toStringAsFixed(1);
    return '${h}h ${m}m ${s}s';
  }

  String _formatDec(double decDeg) {
    final sign = decDeg >= 0 ? '+' : '-';
    final abs = decDeg.abs();
    final d = abs.floor();
    final m = ((abs - d) * 60.0).floor();
    final s = ((((abs - d) * 60.0) - m) * 60.0).toStringAsFixed(1);
    return '$sign$d° $m\' $s"';
  }

  String _azimuthCardinal(double az) {
    const cardinals = [
      'N',
      'NNE',
      'NE',
      'ENE',
      'E',
      'ESE',
      'SE',
      'SSE',
      'S',
      'SSW',
      'SW',
      'WSW',
      'W',
      'WNW',
      'NW',
      'NNW',
    ];
    final idx = ((az + 11.25) / 22.5).floor() % 16;
    return cardinals[idx];
  }

  String _planetTypeLabel(Planet body) {
    if (body.isSun || body.isMoon) return 'Solar System body';
    return switch (body.type) {
      PlanetType.pluto || PlanetType.dwarfPlanet => 'Dwarf planet',
      PlanetType.asteroid => 'Asteroid',
      PlanetType.comet => 'Comet',
      PlanetType.galileanMoon => 'Galilean moon',
      _ => 'Planet',
    };
  }

  String _starSummary(Star selectedStar) {
    final parts = <String>[];
    if (selectedStar.spectralType != null) {
      parts.add('${selectedStar.spectralType} star');
    }
    if (selectedStar.distanceLy != null) {
      parts.add(
        'about ${selectedStar.distanceLy!.toStringAsFixed(1)} light-years away',
      );
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final positionValue = position;
    final isNight = style.nightMode;
    final cardBg = isNight ? const Color(0xF0160404) : const Color(0xF212151B);
    final borderColor = isNight
        ? const Color(0x40FF3B30)
        : AstroTrackColors.hairline;
    final textPrimary = style.textColor;
    final mutedColor = isNight
        ? const Color(0x99FF6B63)
        : AstroTrackColors.textMuted;
    final statusAccent = isNight
        ? const Color(0xFFFF453A)
        : (positionValue?.isVisible == true
              ? AstroTrackColors.amber
              : mutedColor);

    final isPlanet = planet != null;
    final isConstellation = constellation != null;
    final isDeepSky = deepSkyObject != null;

    final String displayName;
    late String subTitle;
    final double raValue;
    final double decValue;

    if (isPlanet) {
      displayName = '${planet!.symbol} ${planet!.name}';
      subTitle = '${planet!.phaseName} • Major Solar System Body';
      raValue = planet!.rightAscension;
      decValue = planet!.declination;
    } else if (isConstellation) {
      displayName = constellation!.name;
      subTitle =
          '${constellation!.englishName} • Constellation (${constellation!.id})';
      raValue = constellation!.centerRa;
      decValue = constellation!.centerDec;
    } else if (isDeepSky) {
      displayName = deepSkyObject!.name;
      subTitle =
          '${deepSkyObject!.catalogueName} • ${deepSkyObject!.objectType}';
      raValue = deepSkyObject!.rightAscension;
      decValue = deepSkyObject!.declination;
    } else {
      displayName = star!.displayName;
      subTitle =
          '${star!.id}${star!.constellationId != null ? ' • ${star!.constellationId}' : ''}';
      raValue = star!.rightAscension;
      decValue = star!.declination;
    }

    if (isPlanet) {
      subTitle = '${planet!.phaseName} • ${_planetTypeLabel(planet!)}';
    } else if (isDeepSky) {
      subTitle =
          '${deepSkyObject!.catalogueName} • ${deepSkyObject!.objectType} • ${deepSkyObject!.visibilityClass} target';
    }

    final dotColor = isNight
        ? const Color(0xFFFF3333)
        : (isPlanet
              ? planet!.baseColor
              : (isConstellation
                    ? AstroTrackColors.accent
                    : (isDeepSky ? const Color(0xFFFFCA80) : star!.color)));
    final double? magValue = isPlanet
        ? planet!.apparentMagnitude
        : (isConstellation
              ? 0.0
              : (isDeepSky
                    ? deepSkyObject!.apparentMagnitude
                    : star!.apparentMagnitude));
    final planetSpecs = isPlanet
        ? PlanetDataService.specs[planet!.name.toLowerCase()]
        : null;
    final description = isDeepSky
        ? '${deepSkyObject!.description}'
              '${deepSkyObject!.distanceLightYears == null ? '' : ' Distance: ${deepSkyObject!.distanceLightYears!.toStringAsFixed(0)} light-years.'}'
              '${deepSkyObject!.constellation == null ? '' : ' Constellation: ${deepSkyObject!.constellation}.'}'
        : (isPlanet
              ? (planet!.description ??
                    planetSpecs?.description ??
                    'Position computed for the selected observation time.')
              : (isConstellation
                    ? '${constellation!.name} is an IAU constellation with ${constellation!.lines.length} mapped outline segments.'
                    : (star?.description ?? _starSummary(star!))));

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 4.0),
      padding: const EdgeInsets.fromLTRB(14.0, 11.0, 14.0, 11.0),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16.0),
        border: Border.all(color: borderColor, width: 0.8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x77000000),
            blurRadius: 22.0,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              // Badge: custom icon for every planet, constellation, deep-sky object, or star
              if (isPlanet)
                PlanetIcon(planet: planet!, size: 38, nightMode: isNight)
              else if (isConstellation)
                ConstellationThumbnail(
                  constellationIdOrName: constellation!.id,
                  size: 40,
                )
              else if (isDeepSky)
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: dotColor.withValues(alpha: 0.14),
                    border: Border.all(
                      color: dotColor.withValues(alpha: 0.35),
                      width: 0.75,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Icon(Icons.blur_on, size: 22, color: dotColor),
                )
              else
                StarGlyphIcon(
                  color: star!.color,
                  apparentMagnitude: star!.apparentMagnitude,
                  size: 36,
                  nightMode: isNight,
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 17.0,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subTitle,
                      style: TextStyle(color: mutedColor, fontSize: 11.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (star?.constellationId != null) ...[
                const SizedBox(width: 8),
                ConstellationThumbnail(
                  constellationIdOrName: star!.constellationId,
                  size: 36,
                ),
                const SizedBox(width: 6),
              ],
              if (positionValue != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: statusAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: statusAccent.withValues(alpha: 0.3),
                      width: 0.6,
                    ),
                  ),
                  child: Text(
                    positionValue.isVisible ? 'UP NOW' : 'BELOW',
                    style: TextStyle(
                      color: statusAccent,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(Icons.close, color: mutedColor, size: 18),
                onPressed: onClose,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(),
              ),
            ],
          ),

          const SizedBox(height: 8),
          Container(height: 0.6, color: borderColor),
          const SizedBox(height: 8),

          // Key metrics strip with Swiss hairline box dividers
          Container(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
            decoration: BoxDecoration(
              color: isNight
                  ? const Color(0x55220505)
                  : AstroTrackColors.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor, width: 0.65),
            ),
            child: Row(
              children: [
                if (isConstellation)
                  Expanded(
                    child: _metricTile(
                      title: 'LINES',
                      value: '${constellation!.lines.length}',
                      primaryColor: textPrimary,
                      subColor: mutedColor,
                    ),
                  )
                else if (magValue != null)
                  Expanded(
                    child: _metricTile(
                      title: 'MAG',
                      value: magValue.toStringAsFixed(2),
                      primaryColor: textPrimary,
                      subColor: mutedColor,
                    ),
                  )
                else
                  Expanded(
                    child: _metricTile(
                      title: 'MAG',
                      value: '—',
                      primaryColor: textPrimary,
                      subColor: mutedColor,
                    ),
                  ),
                Container(width: 0.6, height: 28, color: borderColor),
                Expanded(
                  child: isPlanet
                      ? _metricTile(
                          title: 'DIST',
                          value:
                              '${planet!.distanceMillionKm.toStringAsFixed(1)}M km',
                          primaryColor: textPrimary,
                          subColor: mutedColor,
                        )
                      : isConstellation
                      ? _metricTile(
                          title: 'FIGURE',
                          value: ConstellationAssetService.hasArtwork(
                                constellation!.id,
                              )
                              ? 'Art'
                              : 'Map',
                          primaryColor: isNight
                              ? Colors.redAccent
                              : AstroTrackColors.accent,
                          subColor: mutedColor,
                        )
                      : isDeepSky
                      ? _metricTile(
                          title: 'SIZE',
                          value:
                              deepSkyObject!.angularSizeMajorArcminutes == null
                              ? '—'
                              : '${deepSkyObject!.angularSizeMajorArcminutes!.toStringAsFixed(0)}′',
                          primaryColor: textPrimary,
                          subColor: mutedColor,
                        )
                      : _metricTile(
                          title: 'SPEC',
                          value: star!.spectralType ?? '—',
                          primaryColor: textPrimary,
                          subColor: mutedColor,
                        ),
                ),
                if (position != null) ...[
                  Container(width: 0.6, height: 28, color: borderColor),
                  Expanded(
                    child: _metricTile(
                      title: 'ALT',
                      value: '${position!.altitude.toStringAsFixed(1)}°',
                      primaryColor: position!.isVisible
                          ? (isNight
                                ? Colors.redAccent
                                : AstroTrackColors.accent)
                          : mutedColor,
                      subColor: mutedColor,
                    ),
                  ),
                  Container(width: 0.6, height: 28, color: borderColor),
                  Expanded(
                    child: _metricTile(
                      title: 'AZ',
                      value:
                          '${position!.azimuth.toStringAsFixed(0)}° ${_azimuthCardinal(position!.azimuth)}',
                      primaryColor: textPrimary,
                      subColor: mutedColor,
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 9),

          // Equatorial coordinates on one calm line
          Text(
            'RA ${_formatRa(raValue)}  ·  Dec ${_formatDec(decValue)}',
            style: TextStyle(
              color: mutedColor,
              fontSize: 10.5,
              fontFeatures: AstroTrackType.tabular,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),

          if (visibilitySummary != null &&
              visibilitySummary!.trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(
                  Icons.schedule,
                  size: 12,
                  color: statusAccent,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    visibilitySummary!,
                    style: TextStyle(
                      color: statusAccent,
                      fontSize: 11.0,
                      fontWeight: FontWeight.w500,
                      fontFeatures: AstroTrackType.tabular,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],

          if (description.trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              description,
              style: TextStyle(
                color: textPrimary.withValues(alpha: 0.72),
                fontSize: 11.5,
                height: 1.32,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          const SizedBox(height: 9),

          // Action buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.my_location, size: 15),
                  label: const Text('Center Map'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textPrimary,
                    side: BorderSide(color: borderColor, width: 0.8),
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: onCenterView,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.info_outline, size: 15),
                  label: const Text('Full Details'),
                  style: FilledButton.styleFrom(
                    elevation: 0,
                    backgroundColor: isNight
                        ? const Color(0xFF7A1010)
                        : AstroTrackColors.action,
                    foregroundColor: isNight
                        ? Colors.white
                        : AstroTrackColors.background,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: onFullDetails,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricTile({
    required String title,
    required String value,
    required Color primaryColor,
    required Color subColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          title,
          style: TextStyle(
            color: subColor,
            fontSize: 9.0,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: primaryColor,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            fontFeatures: AstroTrackType.tabular,
          ),
        ),
      ],
    );
  }
}
