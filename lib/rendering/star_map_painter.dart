import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../app/theme.dart';
import '../models/asterism.dart';
import '../models/constellation.dart';
import '../models/deep_sky_object.dart';
import '../models/meteor_shower.dart';
import '../models/planet.dart';
import '../models/sky_position.dart';
import '../models/star.dart';
import '../services/star_sprite_service.dart';
import 'sky_projection.dart';
import 'star_rendering_style.dart';

/// High-performance CustomPainter for rendering stars, planets, Sun, Moon, constellation outlines,
/// coordinate grids, and horizons.
class StarMapPainter extends CustomPainter {
  /// Faint Hipparcos star-hopping stars (mag <= 6.0) shown ONLY at full zoom.
  static const double starHoppingMaxFov = 30.0;
  static const double starHoppingFullFov = 18.0;

  final List<Star> stars;
  final Map<String, SkyPosition> starPositions;
  final List<Star> starHoppingStars;
  final Map<String, SkyPosition> starHoppingPositions;
  final List<Planet> planets;
  final Map<String, SkyPosition> planetPositions;
  final Map<PlanetType, ui.Image>? planetImages;
  final Map<String, ui.Image>? planetImagesById;
  final Map<StarSpectralClass, ui.Image>? starSprites;
  final bool paintBackground;
  final List<Constellation> constellations;
  final Map<String, SkyPosition> constellationPositions;
  final List<List<SkyPosition>> constellationBoundaryPositions;
  final Map<String, ui.Image>? constellationImages;
  final List<DeepSkyObject> deepSkyObjects;
  final Map<String, SkyPosition> deepSkyPositions;
  final List<Asterism> asterisms;
  final List<MeteorShower> activeMeteorShowers;
  final Map<String, SkyPosition> meteorShowerPositions;
  final List<SkyPosition> milkyWayPlanePositions;
  final SkyProjection projection;
  final StarRenderingStyle style;
  final String? selectedStarId;
  final SkyPosition? selectedTargetPosition;
  final String? selectedTargetLabel;
  final double reticlePulse;
  final Function(Map<String, Offset> renderedStarOffsets)? onRenderedPositions;
  Size _paintSize = Size.zero;
  final List<Rect> _placedLabels = <Rect>[];
  late double _starMagLimitCache;

  static final Map<(String, TextStyle, double), TextPainter>
  _labelPainterCache = {};

  static const _shadowDark = [Shadow(color: Color(0xCC040308), blurRadius: 3.0)];

  StarMapPainter({
    required this.stars,
    required this.starPositions,
    this.starHoppingStars = const [],
    this.starHoppingPositions = const {},
    this.planets = const [],
    this.planetPositions = const {},
    this.planetImages,
    this.planetImagesById,
    this.starSprites,
    this.paintBackground = true,
    required this.constellations,
    this.constellationPositions = const {},
    this.constellationBoundaryPositions = const [],
    this.constellationImages,
    this.deepSkyObjects = const [],
    this.deepSkyPositions = const {},
    this.asterisms = const [],
    this.activeMeteorShowers = const [],
    this.meteorShowerPositions = const {},
    this.milkyWayPlanePositions = const [],
    required this.projection,
    required this.style,
    this.selectedStarId,
    this.selectedTargetPosition,
    this.selectedTargetLabel,
    this.reticlePulse = 0.0,
    this.onRenderedPositions,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _paintSize = size;
    _placedLabels.clear();
    _starMagLimitCache = _computeStarMagnitudeLimit();
    final rect = Offset.zero & size;

    // 1. Draw atmospheric background gradient
    if (paintBackground) _drawBackground(canvas, rect);

    _drawMilkyWayPlane(canvas);

    // 2. Draw celestial horizontal grid (altitude rings and azimuth lines)
    if (style.showCelestialGrid) {
      _drawCelestialGrid(canvas, size);
    }

    // 3. Draw horizon and cardinal directions
    if (style.showHorizon) {
      _drawHorizonAndCardinals(canvas, size);
    }

    if (style.showConstellationLines &&
        projection.fieldOfView > 75.0 &&
        constellationBoundaryPositions.isNotEmpty) {
      _drawConstellationBoundaries(canvas);
    }

    // Map to collect screen coordinates of rendered objects (for hit-testing / taps)
    final Map<String, Offset> renderedOffsets = {};

    // 3.5. Draw subtle celestial constellation artwork figures
    if (style.showConstellationArt &&
        (projection.fieldOfView <= 70.0 || selectedStarId != null) &&
        constellationImages != null &&
        constellationImages!.isNotEmpty) {
      _drawConstellationArtwork(canvas, renderedOffsets);
    }

    // 4. Draw constellation lines
    if (style.showConstellationLines) {
      _drawConstellations(canvas, renderedOffsets);
    }

    // 5. Draw faint star-hopping reference stars ONLY at deep/full zoom
    if (starHoppingStars.isNotEmpty &&
        (projection.fieldOfView <= starHoppingMaxFov ||
            (selectedStarId != null &&
                starHoppingPositions.containsKey(selectedStarId)))) {
      _drawStarHoppingStars(canvas, renderedOffsets);
    }

    // 5b. Draw primary stars (optical Airy cores, no GPU blur passes)
    _drawStars(canvas, renderedOffsets, drawLabels: false);

    // 6. Draw Solar System bodies & reserve highest-priority label bounds
    _drawPlanets(canvas, renderedOffsets);

    // 7. Priority-ordered collision-aware labels:
    //    planets (already placed) -> bright stars -> constellations -> deep sky -> asterisms -> meteors
    if (style.showStarLabels) {
      _drawStarLabels(canvas, renderedOffsets);
    }
    if (style.showConstellationNames) {
      _drawConstellationNames(canvas, renderedOffsets);
    }
    _drawDeepSkyObjects(canvas, renderedOffsets);
    _drawAsterisms(canvas);
    _drawMeteorShowers(canvas, renderedOffsets);

    // 8. Draw precision selection reticle (or off-screen directional pointer)
    if (selectedStarId != null) {
      _drawSelectionReticle(canvas, renderedOffsets);
    }
    // Report object screen offsets for hit testing
    if (onRenderedPositions != null) {
      onRenderedPositions!(renderedOffsets);
    }
  }

  void _drawBackground(Canvas canvas, Rect rect) {
    final gradient = RadialGradient(
      center: Alignment.center,
      radius: 1.2,
      colors: [style.skyZenithColor, style.skyHorizonColor, style.groundColor],
      stops: const [0.0, 0.65, 1.0],
    );

    final paint = Paint()..shader = gradient.createShader(rect);
    canvas.drawRect(rect, paint);
  }

  void _drawCelestialGrid(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = style.gridLineColor
      ..strokeWidth = 0.65
      ..style = PaintingStyle.stroke;

    // Altitude rings at 30° and 60°
    for (final alt in [30.0, 60.0]) {
      final path = Path();
      bool firstPoint = true;
      for (double az = 0.0; az <= 360.0; az += 5.0) {
        final pt = projection.projectCoordinates(az, alt);
        if (pt != null) {
          if (firstPoint) {
            path.moveTo(pt.dx, pt.dy);
            firstPoint = false;
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        } else {
          firstPoint = true;
        }
      }
      canvas.drawPath(path, gridPaint);
    }

    // Azimuth lines every 45°
    for (double az = 0.0; az < 360.0; az += 45.0) {
      final path = Path();
      bool firstPoint = true;
      for (double alt = -10.0; alt <= 85.0; alt += 5.0) {
        final pt = projection.projectCoordinates(az, alt);
        if (pt != null) {
          if (firstPoint) {
            path.moveTo(pt.dx, pt.dy);
            firstPoint = false;
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        } else {
          firstPoint = true;
        }
      }
      canvas.drawPath(path, gridPaint);
    }

    // Quiet degree markers along the altitude rings in front of the viewer
    final altLabelStyle = TextStyle(
      color: (style.nightMode
              ? const Color(0x88FF4444)
              : AstroTrackColors.textMuted)
          .withValues(alpha: 0.42),
      fontSize: 9.0,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final labelAz = (projection.centerAzimuth / 45.0).round() * 45.0;
    for (final alt in [30.0, 60.0]) {
      final pt = projection.projectCoordinates(labelAz, alt);
      if (pt != null &&
          pt.dx > 58 &&
          pt.dx < size.width - 28 &&
          pt.dy > 90 &&
          pt.dy < size.height - 96) {
        final tp = _layoutLabel(
          '${alt.toInt()}°',
          altLabelStyle,
          size.width * 0.25,
        );
        tp.paint(canvas, pt + Offset(4.0, -tp.height - 1.0));
      }
    }
  }

  void _drawHorizonAndCardinals(Canvas canvas, Size size) {
    final horizonPaint = Paint()
      ..color = style.horizonLineColor
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke;

    final horizonPath = Path();
    bool first = true;
    for (double az = 0.0; az <= 360.0; az += 3.0) {
      final pt = projection.projectCoordinates(az, 0.0);
      if (pt != null) {
        if (first) {
          horizonPath.moveTo(pt.dx, pt.dy);
          first = false;
        } else {
          horizonPath.lineTo(pt.dx, pt.dy);
        }
      } else {
        first = true;
      }
    }
    canvas.drawPath(horizonPath, horizonPaint);

    // Fine compass tick marks every 15° along the horizon
    final tickPaint = Paint()
      ..color = style.horizonLineColor.withValues(alpha: 0.55)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;
    for (double az = 0.0; az < 360.0; az += 15.0) {
      final isMajor = az % 45.0 == 0.0;
      final ptBottom = projection.projectCoordinates(az, isMajor ? -0.9 : -0.45);
      final ptTop = projection.projectCoordinates(az, isMajor ? 0.9 : 0.45);
      if (ptBottom != null && ptTop != null) {
        canvas.drawLine(ptBottom, ptTop, tickPaint);
      }
    }

    // Cardinal directions
    const cardinals = [
      (az: 0.0, label: 'N'),
      (az: 45.0, label: 'NE'),
      (az: 90.0, label: 'E'),
      (az: 135.0, label: 'SE'),
      (az: 180.0, label: 'S'),
      (az: 225.0, label: 'SW'),
      (az: 270.0, label: 'W'),
      (az: 315.0, label: 'NW'),
    ];

    final majorStyle = TextStyle(
      color: style.cardinalColor,
      fontSize: 13.0,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.0,
      shadows: _shadowDark,
    );
    final intercardinalStyle = TextStyle(
      color: style.cardinalColor.withValues(alpha: 0.72),
      fontSize: 10.0,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      shadows: _shadowDark,
    );

    for (final c in cardinals) {
      final pt = projection.projectCoordinates(c.az, 0.0);
      if (pt != null &&
          pt.dx >= -20 &&
          pt.dx <= size.width + 20 &&
          pt.dy >= -20 &&
          pt.dy <= size.height + 20) {
        final tp = _layoutLabel(
          c.label,
          c.label.length == 1 ? majorStyle : intercardinalStyle,
          _paintSize.width * 0.75,
        );
        final topLeft = pt - Offset(tp.width / 2.0, tp.height + 6.0);
        tp.paint(canvas, topLeft);
        _placedLabels.add(
          Rect.fromLTWH(topLeft.dx, topLeft.dy, tp.width, tp.height).inflate(2),
        );
      }
    }
  }

  double _computeStarMagnitudeLimit() {
    final fovLimit = projection.fieldOfView > 95
        ? 1.5
        : (projection.fieldOfView > 75
              ? 2.5
              : (projection.fieldOfView > 50 ? 4.0 : style.limitingMagnitude));
    return math.min(style.limitingMagnitude, fovLimit);
  }

  bool _isMainConstellation(Constellation constellation) {
    const mainIds = {
      'ori',
      'uma',
      'umi',
      'cas',
      'sco',
      'leo',
      'tau',
      'cyg',
      'gem',
      'and',
      'sgr',
      'vir',
      'cru',
      'cen',
      'peg',
      'lyr',
      'aql',
      'her',
      'per',
      'cma',
      'cmi',
      'oph',
    };
    return mainIds.contains(constellation.id.toLowerCase());
  }

  bool _drawLabel(
    Canvas canvas,
    String text,
    Offset anchor,
    TextStyle textStyle, {
    bool centered = false,
    bool force = false,
    double padding = 3.0,
  }) {
    if (text.isEmpty) return false;
    final painter = _layoutLabel(text, textStyle, _paintSize.width * 0.75);
    final topLeft = centered
        ? anchor - Offset(painter.width / 2.0, painter.height / 2.0)
        : anchor + Offset(7.0, -painter.height / 2.0);
    final rect = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      painter.width,
      painter.height,
    ).inflate(padding);

    if (!force) {
      for (final existing in _placedLabels) {
        if (existing.overlaps(rect)) return false;
      }
    }
    _placedLabels.add(rect);
    painter.paint(canvas, topLeft);
    return true;
  }

  static TextPainter _layoutLabel(
    String text,
    TextStyle style,
    double maxWidth,
  ) {
    final key = (text, style, maxWidth);
    final cached = _labelPainterCache.remove(key);
    if (cached != null) {
      _labelPainterCache[key] = cached;
      return cached;
    }

    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: maxWidth);
    if (_labelPainterCache.length >= 1024) {
      _labelPainterCache.remove(_labelPainterCache.keys.first);
    }
    _labelPainterCache[key] = painter;
    return painter;
  }

  void _drawMilkyWayPlane(Canvas canvas) {
    if (milkyWayPlanePositions.length < 2 || projection.fieldOfView > 95) {
      return;
    }

    final shortestSide = projection.viewportSize.shortestSide;
    final path = Path();
    bool drawing = false;
    for (final position in milkyWayPlanePositions) {
      final point = projection.projectSkyPosition(position);
      if (point == null) {
        drawing = false;
      } else if (!drawing) {
        path.moveTo(point.dx, point.dy);
        drawing = true;
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }

    // Layered feathered galactic plane glow avoids harsh flat stripe edges
    // and costs zero GPU blur passes.
    final layers = style.nightMode
        ? const [
            (0.20, 0x09FF2222),
            (0.11, 0x0AFF3333),
            (0.05, 0x0CFF4444),
          ]
        : const [
            (0.24, 0x093A5270),
            (0.14, 0x0B4B6B8F),
            (0.075, 0x0B6D92B5),
            (0.028, 0x0DA8C7E2),
          ];
    final bandPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final (widthFactor, argb) in layers) {
      bandPaint
        ..color = Color(argb)
        ..strokeWidth = shortestSide * widthFactor;
      canvas.drawPath(path, bandPaint);
    }
  }

  void _drawConstellationArtwork(
    Canvas canvas,
    Map<String, Offset> offsetCache,
  ) {
    if (constellationImages == null || constellationImages!.isEmpty) return;

    for (final con in constellations) {
      final pos = constellationPositions[con.id];
      if (pos == null) continue;

      final pt = projection.projectSkyPosition(pos);
      if (pt == null) continue;

      // Cache screen position for hit testing and selection reticle
      offsetCache[con.id] = pt;
      offsetCache[con.name.toLowerCase()] = pt;

      final key = con.id.toLowerCase();
      final isSelected =
          selectedStarId != null &&
          (selectedStarId!.toLowerCase() == con.id.toLowerCase() ||
              selectedStarId!.toLowerCase() == con.name.toLowerCase());

      if (!isSelected && projection.fieldOfView > 70.0) continue;

      // Only draw dedicated artwork for constellations that have it,
      // or default artwork if explicitly selected by the user.
      final img =
          constellationImages![key] ??
          (isSelected ? constellationImages!['default'] : null);
      if (img == null) continue;

      // Ethereal mythological glow opacity
      final alpha = isSelected ? 0.88 : (style.nightMode ? 0.18 : 0.34);

      final artSize =
          (projection.viewportSize.shortestSide *
                  0.40 *
                  (65.0 / projection.fieldOfView))
              .clamp(125.0, 420.0);

      // Standard alpha blending avoids costly GPU screen-blend readback passes
      // during continuous zoom while our transparent PNG plates glow cleanly.
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: alpha)
        ..filterQuality = FilterQuality.low;

      if (style.nightMode) {
        paint.colorFilter = const ColorFilter.mode(
          Color(0xFFFF3333),
          BlendMode.srcATop,
        );
      }

      final dst = Rect.fromCenter(center: pt, width: artSize, height: artSize);
      final src = Rect.fromLTWH(
        0,
        0,
        img.width.toDouble(),
        img.height.toDouble(),
      );
      canvas.drawImageRect(img, src, dst, paint);
    }
  }

  void _drawConstellations(Canvas canvas, Map<String, Offset> offsetCache) {
    final defaultLinePaint = Paint()
      ..color = style.constellationLineColor
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;

    final selectedLinePaint = Paint()
      ..color = style.nightMode
          ? const Color(0xFFFF453A)
          : const Color(0xFFD4EEF9)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    for (final con in constellations) {
      final isSelected =
          selectedStarId != null &&
          (selectedStarId!.toLowerCase() == con.id.toLowerCase() ||
              selectedStarId!.toLowerCase() == con.name.toLowerCase());
      if (projection.fieldOfView > 90.0 &&
          !_isMainConstellation(con) &&
          !isSelected) {
        continue;
      }
      final linePaint = isSelected ? selectedLinePaint : defaultLinePaint;

      for (final line in con.lines) {
        final pos1 = starPositions[line.starId1];
        final pos2 = starPositions[line.starId2];

        if (pos1 == null || pos2 == null) continue;

        final pt1 =
            offsetCache[line.starId1] ?? projection.projectSkyPosition(pos1);
        final pt2 =
            offsetCache[line.starId2] ?? projection.projectSkyPosition(pos2);

        if (pt1 != null && pt2 != null) {
          // Guard against wrapping glitches across projection boundary
          final distSq =
              (pt2.dx - pt1.dx) * (pt2.dx - pt1.dx) +
              (pt2.dy - pt1.dy) * (pt2.dy - pt1.dy);
          if (distSq < 150000) {
            canvas.drawLine(pt1, pt2, linePaint);
          }
        }
      }
    }
  }

  void _drawConstellationBoundaries(Canvas canvas) {
    final paint = Paint()
      ..color = style.nightMode
          ? const Color(0x42FF3333)
          : AstroTrackColors.secondary.withValues(alpha: 0.16)
      ..strokeWidth = 0.75
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final boundary in constellationBoundaryPositions) {
      final path = Path();
      var drawing = false;
      for (final position in boundary) {
        final point = projection.projectSkyPosition(position);
        if (point == null) {
          drawing = false;
        } else if (!drawing) {
          path.moveTo(point.dx, point.dy);
          drawing = true;
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  void _drawAsterisms(Canvas canvas) {
    if (projection.fieldOfView > 75.0) return;
    final linePaint = Paint()
      ..color = style.nightMode
          ? const Color(0x66FF6666)
          : const Color(0x9976B7FF)
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke;
    final labelStyle = TextStyle(
      color: style.nightMode
          ? const Color(0xFFFF7777)
          : const Color(0xFFD1E5FF),
      fontSize: 10.0,
      fontWeight: FontWeight.w600,
      shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
    );

    for (final asterism in asterisms) {
      final points = <String, Offset>{};
      for (final line in asterism.lines) {
        if (line.length < 2) continue;
        final firstPosition = starPositions[line[0]];
        final secondPosition = starPositions[line[1]];
        if (firstPosition == null || secondPosition == null) continue;
        final first = projection.projectSkyPosition(firstPosition);
        final second = projection.projectSkyPosition(secondPosition);
        if (first == null || second == null) continue;
        final distanceSquared =
            (first.dx - second.dx) * (first.dx - second.dx) +
            (first.dy - second.dy) * (first.dy - second.dy);
        if (distanceSquared > 150000) continue;
        canvas.drawLine(first, second, linePaint);
        points[line[0]] = first;
        points[line[1]] = second;
      }
      if (points.isEmpty) continue;
      final center =
          points.values.fold<Offset>(Offset.zero, (sum, point) => sum + point) /
          points.length.toDouble();
      if (projection.fieldOfView <= 65.0) {
        _drawLabel(canvas, asterism.name, center, labelStyle, centered: true);
      }
    }
  }

  bool _isDeepSkyVisible(DeepSkyObject object, bool selected) {
    if (selected) return true;
    final fov = projection.fieldOfView;
    if (object.visibilityClass == 'marker') return fov <= 55.0;
    if (object.visibilityClass == 'feature') return fov <= 75.0;
    if (object.visibilityClass == 'telescopic') return fov <= 38.0;
    if (fov > 70.0) return false;

    final magnitude = object.apparentMagnitude;
    final sizeArcminutes = object.angularSizeMajorArcminutes ?? 0.0;
    final apparentFraction = sizeArcminutes / (60.0 * fov);
    if (fov > 48.0) {
      return magnitude == null
          ? apparentFraction >= 0.012
          : magnitude <= 6.5 || apparentFraction >= 0.02;
    }
    if (fov > 32.0) return magnitude == null || magnitude <= 9.0;
    return magnitude == null || magnitude <= 12.0;
  }

  void _drawDeepSkyObjects(Canvas canvas, Map<String, Offset> offsetCache) {
    final labelStyle = TextStyle(
      color: style.nightMode
          ? const Color(0xFFFF7777)
          : const Color(0xFFFFD180),
      fontSize: 10.0,
      fontWeight: FontWeight.w600,
      shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
    );
    for (final object in deepSkyObjects) {
      final selected = object.id == selectedStarId;
      if (!_isDeepSkyVisible(object, selected)) continue;
      final position = deepSkyPositions[object.id];
      if (position == null) continue;
      final point = projection.projectSkyPosition(position);
      if (point == null) continue;
      offsetCache[object.id] = point;

      final majorArcminutes = object.angularSizeMajorArcminutes ?? 12.0;
      final minorArcminutes =
          object.angularSizeMinorArcminutes ?? majorArcminutes;
      final isDarkNebula = object.objectType.toLowerCase().contains(
        'dark nebula',
      );
      final maxDiameter = isDarkNebula ? _paintSize.shortestSide * 0.62 : 38.0;
      final diameterX =
          (majorArcminutes /
                  (60.0 * projection.fieldOfView) *
                  projection.viewportSize.shortestSide)
              .clamp(5.0, maxDiameter);
      final diameterY =
          (minorArcminutes /
                  (60.0 * projection.fieldOfView) *
                  projection.viewportSize.shortestSide)
              .clamp(4.0, isDarkNebula ? maxDiameter : 30.0);
      final color = style.nightMode
          ? const Color(0xFFFF5555)
          : (selected
                ? AstroTrackColors.accent
                : (isDarkNebula
                      ? const Color(0xFF9EB0C1)
                      : const Color(0xFFFFCA80)));
      final marker = Rect.fromCenter(
        center: point,
        width: diameterX,
        height: diameterY,
      );
      canvas.drawOval(
        marker,
        Paint()
          ..color = isDarkNebula
              ? const Color(
                  0xFF090F16,
                ).withValues(alpha: selected ? 0.36 : 0.22)
              : color.withValues(alpha: selected ? 0.28 : 0.15),
      );
      canvas.drawOval(
        marker,
        Paint()
          ..color = color.withValues(alpha: selected ? 0.95 : 0.75)
          ..strokeWidth = selected ? 1.8 : 1.1
          ..style = PaintingStyle.stroke,
      );
      final labelEnabled =
          style.showStarLabels && (selected || projection.fieldOfView <= 55.0);
      if (labelEnabled) {
        final label = object.name;
        _drawLabel(
          canvas,
          label,
          point + Offset(diameterX / 2.0 + 3.0, 0),
          labelStyle,
        );
      }
    }
  }

  void _drawMeteorShowers(Canvas canvas, Map<String, Offset> offsetCache) {
    if (projection.fieldOfView > 95.0) return;
    for (final shower in activeMeteorShowers) {
      final position = meteorShowerPositions[shower.id];
      if (position == null) continue;
      final point = projection.projectSkyPosition(position);
      if (point == null) continue;
      offsetCache['SHOWER:${shower.id}'] = point;
      final color = style.nightMode
          ? const Color(0xFFFF5555)
          : const Color(0xFF80DEEA);
      final paint = Paint()
        ..color = color.withValues(alpha: 0.9)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        point + const Offset(-5, 0),
        point + const Offset(5, 0),
        paint,
      );
      canvas.drawLine(
        point + const Offset(0, -5),
        point + const Offset(0, 5),
        paint,
      );
      if (projection.fieldOfView <= 70.0 && style.showStarLabels) {
        _drawLabel(
          canvas,
          '${shower.name} radiant',
          point + const Offset(7, 0),
          TextStyle(
            color: color,
            fontSize: 9.5,
            shadows: const [Shadow(color: Colors.black, blurRadius: 4)],
          ),
        );
      }
    }
  }

  void _drawStarHoppingStars(
    Canvas canvas,
    Map<String, Offset> offsetCache,
  ) {
    final fov = projection.fieldOfView;
    final fade = fov <= starHoppingFullFov
        ? 1.0
        : ((starHoppingMaxFov - fov) /
                  (starHoppingMaxFov - starHoppingFullFov))
              .clamp(0.0, 1.0);
    // Progressive magnitude limit keeps wide zoom airy and full zoom richly populated:
    //  - FOV 30° -> 21°: mag <= 6.0
    //  - FOV 21° -> 14°: mag <= 6.6
    //  - FOV <= 14°:     mag <= 7.0 (all 15,326 star-hopping stars)
    final fovMagLimit = fov <= 14.0
        ? 7.05
        : (fov <= 21.0
              ? 6.0 + ((21.0 - fov) / 7.0) * 1.05
              : 6.0);
    final magLimit = math.min(
      math.max(style.limitingMagnitude, fovMagLimit),
      7.05,
    );
    final corePaint = Paint()..style = PaintingStyle.fill;

    for (final star in starHoppingStars) {
      final isSelected = star.id == selectedStarId;
      if (!isSelected && star.apparentMagnitude > magLimit) {
        if (selectedStarId == null) break;
        continue;
      }
      if (!isSelected && fade <= 0.0) {
        continue;
      }
      final pos = starHoppingPositions[star.id];
      if (pos == null) continue;
      final pt = projection.projectSkyPosition(pos);
      if (pt == null ||
          pt.dx < 0 ||
          pt.dx > _paintSize.width ||
          pt.dy < 0 ||
          pt.dy > _paintSize.height) {
        continue;
      }

      if (isSelected || star.apparentMagnitude <= 6.2) {
        offsetCache[star.id] = pt;
      }
      final magAlpha = ((7.4 - star.apparentMagnitude) / 4.8).clamp(0.24, 0.92);
      final alpha = isSelected ? 1.0 : magAlpha * fade;
      final radius = (2.15 - (star.apparentMagnitude - 2.0) * 0.27).clamp(
        0.75,
        2.0,
      );
      corePaint.color = (style.nightMode ? const Color(0xFFFF453A) : star.color)
          .withValues(alpha: alpha);
      canvas.drawCircle(pt, radius, corePaint);

      if (isSelected ||
          (style.showStarLabels &&
              _placedLabels.length < 90 &&
              ((projection.fieldOfView <= 18.0 &&
                      star.apparentMagnitude <= 5.8) ||
                  (projection.fieldOfView <= 12.5 &&
                      star.apparentMagnitude <= 6.4)))) {
        _drawLabel(
          canvas,
          star.id,
          pt + Offset(radius + 3.0, 0),
          TextStyle(
            color: isSelected
                ? style.textColor
                : style.secondaryTextColor.withValues(alpha: 0.72),
            fontSize: isSelected ? 10.5 : 9.0,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            shadows: _shadowDark,
          ),
          force: isSelected,
        );
      }
    }
  }

  void _drawStars(
    Canvas canvas,
    Map<String, Offset> offsetCache, {
    bool drawLabels = true,
  }) {
    final corePaint = Paint()..style = PaintingStyle.fill;
    final innerCorePaint = Paint()..style = PaintingStyle.fill;
    final haloPaint = Paint()..style = PaintingStyle.fill;
    final spritePaint = Paint()..filterQuality = FilterQuality.low;
    if (style.nightMode) {
      spritePaint.colorFilter = const ColorFilter.mode(
        Color(0xFFFF3B30),
        BlendMode.srcATop,
      );
    }
    final spikePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final labelStyle = drawLabels
        ? TextStyle(
            color: style.nightMode ? style.textColor : AstroTrackColors.warm,
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.2,
            shadows: _shadowDark,
          )
        : null;

    for (final star in stars) {
      final isSelected = star.id == selectedStarId;

      if (style.hideLeastFamousStars &&
          projection.fieldOfView > 80.0 &&
          !star.isFamous &&
          !isSelected) {
        continue;
      }

      if (star.apparentMagnitude > _starMagLimitCache && !isSelected) {
        continue;
      }

      final pos = starPositions[star.id];
      if (pos == null) continue;

      final pt = offsetCache[star.id] ?? projection.projectSkyPosition(pos);
      if (pt == null) continue;

      offsetCache[star.id] = pt;

      final radius = style.getStarRadius(star.apparentMagnitude);
      final alpha = style.getStarAlpha(star.apparentMagnitude);
      final starColor = style.nightMode ? const Color(0xFFFF4444) : star.color;

      final ui.Image? sprite =
          (starSprites != null && (star.apparentMagnitude <= 2.4 || isSelected))
          ? starSprites![StarSpriteService.classify(star)]
          : null;
      if (sprite != null) {
        final spriteScale = star.apparentMagnitude <= -0.5
            ? 8.4
            : star.apparentMagnitude <= 0.5
            ? 7.2
            : star.apparentMagnitude <= 1.5
            ? 6.0
            : 5.0;
        final spriteSize = (radius * spriteScale).clamp(16.0, 56.0);
        spritePaint.color = Colors.white.withValues(
          alpha: (alpha * (isSelected ? 1.0 : 0.92)).clamp(0.0, 1.0),
        );
        canvas.drawImageRect(
          sprite,
          Rect.fromLTWH(
            0,
            0,
            sprite.width.toDouble(),
            sprite.height.toDouble(),
          ),
          Rect.fromCenter(center: pt, width: spriteSize, height: spriteSize),
          spritePaint,
        );
      } else {
        // Zero-blur optical Airy halo for bright stars (fallback / fast path)
        if (star.apparentMagnitude <= 1.2) {
          final magFactor = star.apparentMagnitude <= 0.0 ? 3.0 : 2.15;
          haloPaint.color = starColor.withValues(alpha: alpha * 0.14);
          canvas.drawCircle(pt, radius * magFactor, haloPaint);
          haloPaint.color = starColor.withValues(alpha: alpha * 0.26);
          canvas.drawCircle(pt, radius * (magFactor * 0.56), haloPaint);
        }

        // Delicate tapering diffraction spikes only for magnitude <= 0.2 landmarks
        if (star.apparentMagnitude <= 0.2) {
          final spikeLen = star.apparentMagnitude <= -0.5 ? 11.5 : 7.5;
          spikePaint
            ..color = starColor.withValues(alpha: alpha * 0.28)
            ..strokeWidth = 0.7;
          canvas.drawLine(
            pt + Offset(-spikeLen, 0),
            pt + Offset(spikeLen, 0),
            spikePaint,
          );
          canvas.drawLine(
            pt + Offset(0, -spikeLen),
            pt + Offset(0, spikeLen),
            spikePaint,
          );
        }

        // Tinted outer star body + hot bright center for natural optical depth
        corePaint.color = starColor.withValues(alpha: alpha);
        canvas.drawCircle(pt, radius, corePaint);
        if (radius >= 2.2) {
          innerCorePaint.color =
              (style.nightMode ? const Color(0xFFFFAAAA) : Colors.white)
                  .withValues(alpha: alpha * 0.85);
          canvas.drawCircle(pt, radius * 0.48, innerCorePaint);
        }
      }

      if (drawLabels &&
          labelStyle != null &&
          style.showStarLabels &&
          (star.apparentMagnitude <=
                  _starLabelMagnitudeLimit(projection.fieldOfView) ||
              isSelected)) {
        final label = star.commonName ?? star.bayerDesignation ?? '';
        if (label.isNotEmpty) {
          _drawLabel(
            canvas,
            label,
            pt + Offset(radius + 2.5, 0),
            labelStyle,
            force: isSelected,
          );
        }
      }
    }
  }

  double _starLabelMagnitudeLimit(double fov) {
    if (fov > 95.0) return 0.8;
    if (fov > 72.0) return 1.8;
    if (fov > 50.0) return 3.0;
    if (fov > 32.0) return 4.5;
    return 7.1;
  }

  void _drawStarLabels(Canvas canvas, Map<String, Offset> offsetCache) {
    final fov = projection.fieldOfView;
    final labelMagLimit = _starLabelMagnitudeLimit(fov);
    final labelStyle = TextStyle(
      color: style.nightMode ? style.textColor : AstroTrackColors.warm,
      fontSize: fov <= 36.0 ? 11.0 : 10.2,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.15,
      shadows: _shadowDark,
    );
    for (final star in stars) {
      final isSelected = star.id == selectedStarId;
      if (!isSelected && star.apparentMagnitude > labelMagLimit) {
        continue;
      }
      if (!isSelected && star.apparentMagnitude > _starMagLimitCache) {
        continue;
      }
      final pt = offsetCache[star.id];
      if (pt == null) continue;
      final rawLabel = star.commonName ?? star.bayerDesignation;
      final label = (rawLabel != null && rawLabel.isNotEmpty)
          ? rawLabel
          : (fov <= 24.0 ? star.id : '');
      if (label.isEmpty) continue;
      final radius = style.getStarRadius(star.apparentMagnitude);
      _drawLabel(
        canvas,
        label,
        pt + Offset(radius + 2.5, 0),
        isSelected
            ? labelStyle.copyWith(
                color: style.textColor,
                fontWeight: FontWeight.w600,
              )
            : labelStyle,
        force: isSelected,
      );
    }
  }

  void _drawPlanets(Canvas canvas, Map<String, Offset> offsetCache) {
    for (final planet in planets) {
      final isSelected = planet.id == selectedStarId;
      final isMinorBody =
          planet.type == PlanetType.asteroid ||
          planet.type == PlanetType.dwarfPlanet ||
          planet.type == PlanetType.comet;
      final pos = planetPositions[planet.id];
      if (pos == null) continue;

      final color = style.nightMode
          ? const Color(0xFFFF3333)
          : planet.baseColor;
      final pt = projection.projectSkyPosition(pos);
      if (pt == null ||
          pt.dx < 0.0 ||
          pt.dx > _paintSize.width ||
          pt.dy < 0.0 ||
          pt.dy > _paintSize.height) {
        continue;
      }

      offsetCache[planet.id] = pt;

      final img =
          planetImagesById?[planet.id.toUpperCase()] ??
          planetImages?[planet.type];
      var markerRadius = 10.0;
      if (img != null) {
        // Render photorealistic Solar System sprite instead of a dot!
        double renderSize;
        if (planet.isSun) {
          renderSize = 54.0;
        } else if (planet.type == PlanetType.saturn) {
          renderSize = 62.0; // wider to accommodate full Cassini ring span!
        } else if (planet.type == PlanetType.uranus) {
          renderSize = 40.0; // accommodates delicate vertical ice rings!
        } else if (planet.type == PlanetType.jupiter) {
          renderSize = 38.0;
        } else if (planet.type == PlanetType.comet) {
          renderSize = 36.0; // comet coma + tail sweep
        } else if (planet.isMoon) {
          renderSize = 30.0;
        } else if (planet.type == PlanetType.venus) {
          renderSize = 26.0;
        } else if (planet.type == PlanetType.mars) {
          renderSize = 25.0;
        } else if (planet.type == PlanetType.mercury) {
          renderSize = 21.0;
        } else if (planet.type == PlanetType.pluto) {
          renderSize = 18.0;
        } else if (planet.isGalileanMoon) {
          renderSize = 14.0;
        } else if (isMinorBody) {
          renderSize = 18.0;
        } else {
          renderSize = 26.0; // Neptune
        }
        markerRadius = renderSize / 2.0;

        // Soft layered optical halo (no GPU MaskFilter.blur stall)
        final haloColor = style.nightMode
            ? const Color(0xFFFF3333)
            : (planet.isSun ? const Color(0xFFFFC95C) : color);
        final haloPaint = Paint()..style = PaintingStyle.fill;
        haloPaint.color = haloColor.withValues(
          alpha: planet.isSun ? 0.16 : 0.08,
        );
        canvas.drawCircle(pt, renderSize * (planet.isSun ? 0.68 : 0.60), haloPaint);
        haloPaint.color = haloColor.withValues(
          alpha: planet.isSun ? 0.22 : 0.12,
        );
        canvas.drawCircle(pt, renderSize * (planet.isSun ? 0.50 : 0.48), haloPaint);

        // Draw the textured 3D planet image
        final dstRect = Rect.fromCenter(
          center: pt,
          width: renderSize,
          height: renderSize,
        );
        final srcRect = Rect.fromLTWH(
          0,
          0,
          img.width.toDouble(),
          img.height.toDouble(),
        );
        final imgPaint = Paint()..filterQuality = FilterQuality.medium;
        if (style.nightMode) {
          imgPaint.colorFilter = const ColorFilter.mode(
            Color(0xFFFF3333),
            BlendMode.srcATop,
          );
        }
        canvas.drawImageRect(img, srcRect, dstRect, imgPaint);
      } else if (planet.isSun) {
        // Fallback: Radiant golden corona & disk (zero-blur concentric rings)
        markerRadius = 24.0;
        canvas.drawCircle(
          pt,
          24.0,
          Paint()..color = color.withValues(alpha: 0.14),
        );
        canvas.drawCircle(
          pt,
          16.5,
          Paint()..color = color.withValues(alpha: 0.30),
        );
        canvas.drawCircle(pt, 11.0, Paint()..color = color);
      } else if (planet.isMoon) {
        // Fallback: Lunar disk with phase illumination
        markerRadius = 15.0;
        canvas.drawCircle(
          pt,
          15.5,
          Paint()..color = color.withValues(alpha: 0.14),
        );

        final darkPaint = Paint()..color = const Color(0xFF1E242B);
        canvas.drawCircle(pt, 10.0, darkPaint);

        final litPaint = Paint()..color = color;
        if (planet.illuminatedFraction > 0.8) {
          canvas.drawCircle(pt, 10.0, litPaint);
        } else {
          final crescentPath = Path()
            ..addArc(
              Rect.fromCircle(center: pt, radius: 10.0),
              -math.pi / 2,
              math.pi,
            )
            ..lineTo(pt.dx, pt.dy - 10.0);
          canvas.drawPath(crescentPath, litPaint);
        }
      } else if (planet.type == PlanetType.saturn) {
        // Fallback Saturn: Disk with dual ring system
        markerRadius = 16.0;
        canvas.drawCircle(
          pt,
          14.0,
          Paint()..color = color.withValues(alpha: 0.12),
        );

        final ringPaint = Paint()
          ..color = color.withValues(alpha: 0.82)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0;
        final innerRingPaint = Paint()
          ..color = color.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0;

        canvas.save();
        canvas.translate(pt.dx, pt.dy);
        canvas.rotate(0.35);
        canvas.drawOval(const Rect.fromLTWH(-16, -5, 32, 10), ringPaint);
        canvas.drawOval(const Rect.fromLTWH(-12, -3.5, 24, 7), innerRingPaint);
        canvas.restore();

        canvas.drawCircle(pt, 6.5, Paint()..color = color);
      } else if (planet.type == PlanetType.jupiter) {
        markerRadius = 16.0;
        canvas.drawCircle(
          pt,
          16.0,
          Paint()..color = color.withValues(alpha: 0.12),
        );
        canvas.drawCircle(
          pt,
          11.2,
          Paint()..color = color.withValues(alpha: 0.24),
        );
        canvas.drawCircle(pt, 8.0, Paint()..color = color);

        final bandPaint = Paint()
          ..color = const Color(0xFFD78B45).withValues(alpha: 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        canvas.drawLine(
          pt + const Offset(-6.2, -1.8),
          pt + const Offset(6.2, -1.8),
          bandPaint,
        );
        canvas.drawLine(
          pt + const Offset(-6.2, 1.8),
          pt + const Offset(6.2, 1.8),
          bandPaint,
        );
      } else if (planet.type == PlanetType.pluto) {
        markerRadius = 5.0;
        canvas.drawCircle(
          pt,
          5.5,
          Paint()..color = color.withValues(alpha: 0.18),
        );
        canvas.drawCircle(pt, 3.2, Paint()..color = color);
      } else {
        markerRadius = 9.0;
        canvas.drawCircle(
          pt,
          9.5,
          Paint()..color = color.withValues(alpha: 0.18),
        );
        canvas.drawCircle(pt, 5.2, Paint()..color = color);
      }

      // Planet label: major Solar System bodies remain clearly labeled even at
      // minimum zoom (wide FOV) so you can always spot Sun, Moon, and planets.
      final isMajorBody = !isMinorBody && !planet.isGalileanMoon;
      final labelVisible = planet.isGalileanMoon
          ? projection.fieldOfView <= 28.0 || isSelected
          : (isMinorBody ? projection.fieldOfView <= 42.0 || isSelected : true);
      if ((style.showStarLabels && labelVisible) ||
          isMajorBody ||
          isSelected) {
        final labelText = planet.name;
        _drawLabel(
          canvas,
          labelText,
          pt + Offset(markerRadius - 4.0, -4.0),
          TextStyle(
            color: style.nightMode
                ? Colors.redAccent
                : (pos.altitude < 0
                      ? style.textColor.withValues(alpha: 0.72)
                      : style.textColor),
            fontSize: isMajorBody ? 11.5 : 10.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            shadows: _shadowDark,
          ),
          force: isMajorBody || isSelected,
        );
      }
    }
  }

  void _drawConstellationNames(Canvas canvas, Map<String, Offset> offsetCache) {
    final fov = projection.fieldOfView;
    final conTextStyle = TextStyle(
      color: style.secondaryTextColor.withValues(
        alpha: fov <= 55.0 ? 0.94 : 0.80,
      ),
      fontSize: fov <= 45.0 ? 12.2 : (fov <= 72.0 ? 11.2 : 10.2),
      letterSpacing: 1.15,
      fontWeight: FontWeight.w600,
      shadows: _shadowDark,
    );

    for (final con in constellations) {
      final isSelected =
          selectedStarId != null &&
          (selectedStarId!.toLowerCase() == con.id.toLowerCase() ||
              selectedStarId!.toLowerCase() == con.name.toLowerCase());
      // Keep widest view clean with landmark constellations, then reveal all
      // 88 constellation names as the user zooms in.
      if (fov > 95.0 && !_isMainConstellation(con) && !isSelected) {
        continue;
      }
      final pos = constellationPositions[con.id];
      final pt = pos != null ? projection.projectSkyPosition(pos) : null;
      if (pt != null) {
        offsetCache[con.id] = pt;
        offsetCache[con.name.toLowerCase()] = pt;

        final styleToUse = isSelected
            ? conTextStyle.copyWith(
                color: style.selectionColor,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                letterSpacing: 1.3,
              )
            : conTextStyle;

        _drawLabel(
          canvas,
          con.name.toUpperCase(),
          pt,
          styleToUse,
          centered: true,
          force: isSelected,
        );
      }
    }
  }

  void _drawSelectionReticle(Canvas canvas, Map<String, Offset> offsetCache) {
    final pt = offsetCache[selectedStarId];
    if (pt == null ||
        pt.dx < 14 ||
        pt.dx > _paintSize.width - 14 ||
        pt.dy < 14 ||
        pt.dy > _paintSize.height - 14) {
      _drawOffscreenPointer(canvas);
      return;
    }

    // Scale bracket radius up smoothly for large bodies (Sun, Saturn, Jupiter)
    double baseRadius = 21.0;
    for (final p in planets) {
      if (p.id == selectedStarId) {
        if (p.type == PlanetType.saturn) {
          baseRadius = 34.0;
        } else if (p.isSun) {
          baseRadius = 31.0;
        } else if (p.type == PlanetType.uranus ||
            p.type == PlanetType.jupiter ||
            p.type == PlanetType.comet) {
          baseRadius = 26.0;
        } else if (p.isMoon) {
          baseRadius = 23.0;
        }
        break;
      }
    }

    final pulseAlpha = 0.78 + (0.22 * (1.0 - reticlePulse));
    final color = style.selectionColor;

    // Soft pulsing outer locator ring so the highlighted body pops unmistakably
    final haloRingRadius = baseRadius + 7.0 + (reticlePulse * 9.0);
    canvas.drawCircle(
      pt,
      haloRingRadius,
      Paint()
        ..color = color.withValues(alpha: 0.24 * (1.0 - reticlePulse))
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(
      pt,
      baseRadius - 2.0,
      Paint()
        ..color = color.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );

    final reticlePaint = Paint()
      ..color = color.withValues(alpha: pulseAlpha)
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Breathing precision corner-bracket finder reticle in Optical Amber
    final r = baseRadius + (reticlePulse * 3.5);
    const arm = 8.0;
    // Top-left
    canvas.drawLine(pt + Offset(-r, -r + arm), pt + Offset(-r, -r), reticlePaint);
    canvas.drawLine(pt + Offset(-r, -r), pt + Offset(-r + arm, -r), reticlePaint);
    // Top-right
    canvas.drawLine(pt + Offset(r - arm, -r), pt + Offset(r, -r), reticlePaint);
    canvas.drawLine(pt + Offset(r, -r), pt + Offset(r, -r + arm), reticlePaint);
    // Bottom-right
    canvas.drawLine(pt + Offset(r, r - arm), pt + Offset(r, r), reticlePaint);
    canvas.drawLine(pt + Offset(r, r), pt + Offset(r - arm, r), reticlePaint);
    // Bottom-left
    canvas.drawLine(pt + Offset(-r + arm, r), pt + Offset(-r, r), reticlePaint);
    canvas.drawLine(pt + Offset(-r, r), pt + Offset(-r, r - arm), reticlePaint);

    // 4 delicate inward-pointing locator ticks on the cardinal edges
    final tickStart = r + 5.5;
    final tickEnd = r + 1.0;
    canvas.drawLine(pt + Offset(0, -tickStart), pt + Offset(0, -tickEnd), reticlePaint);
    canvas.drawLine(pt + Offset(0, tickStart), pt + Offset(0, tickEnd), reticlePaint);
    canvas.drawLine(pt + Offset(-tickStart, 0), pt + Offset(-tickEnd, 0), reticlePaint);
    canvas.drawLine(pt + Offset(tickStart, 0), pt + Offset(tickEnd, 0), reticlePaint);

    // Subtle pointer chevron floating above the reticle for instant visual lock
    final arrowTipY = pt.dy - r - 11.0 - (reticlePulse * 2.5);
    final arrowPath = Path()
      ..moveTo(pt.dx - 5.5, arrowTipY - 6.0)
      ..lineTo(pt.dx, arrowTipY)
      ..lineTo(pt.dx + 5.5, arrowTipY - 6.0)
      ..close();
    canvas.drawPath(
      arrowPath,
      Paint()..color = color.withValues(alpha: pulseAlpha),
    );
  }

  void _drawOffscreenPointer(Canvas canvas) {
    final targetPos = selectedTargetPosition;
    if (targetPos == null || _paintSize.isEmpty) return;

    final bearing = projection.bearingTo(targetPos);
    final dir = bearing.direction;
    final center = Offset(_paintSize.width / 2.0, _paintSize.height / 2.0);

    // Keep arrow clear of top HUD & bottom floating dock / info card.
    const marginX = 36.0;
    const marginTop = 104.0;
    const marginBottom = 210.0;
    final maxRx = math.max(center.dx - marginX, 24.0);
    final maxRyTop = math.max(center.dy - marginTop, 24.0);
    final maxRyBottom = math.max(_paintSize.height - marginBottom - center.dy, 24.0);

    final tx = dir.dx.abs() > 1e-5 ? maxRx / dir.dx.abs() : double.infinity;
    final ty = dir.dy > 1e-5
        ? maxRyBottom / dir.dy
        : (dir.dy < -1e-5 ? maxRyTop / (-dir.dy) : double.infinity);
    final t = math.min(tx, ty);
    final anchor = center + dir * t;

    final color = style.selectionColor;
    final pulseAlpha = 0.82 + (0.18 * (1.0 - reticlePulse));
    final perp = Offset(-dir.dy, dir.dx);
    final tip = anchor + dir * (10.0 + reticlePulse * 3.0);
    final baseLeft = anchor - dir * 5.0 + perp * 7.5;
    final baseRight = anchor - dir * 5.0 - perp * 7.5;

    final chevron = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(baseLeft.dx, baseLeft.dy)
      ..lineTo(anchor.dx - dir.dx * 1.5, anchor.dy - dir.dy * 1.5)
      ..lineTo(baseRight.dx, baseRight.dy)
      ..close();
    canvas.drawPath(
      chevron,
      Paint()..color = color.withValues(alpha: pulseAlpha),
    );

    final label = selectedTargetLabel;
    if (label != null && label.isNotEmpty) {
      final tp = _layoutLabel(
        '$label · ${bearing.angleDegrees.round()}°',
        TextStyle(
          color: color.withValues(alpha: pulseAlpha),
          fontSize: 11.0,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
          shadows: _shadowDark,
          fontFeatures: AstroTrackType.tabular,
        ),
        _paintSize.width * 0.45,
      );
      final labelOffset = Offset(
        (anchor.dx - dir.dx * 22.0 - tp.width / 2.0).clamp(
          16.0,
          math.max(16.0, _paintSize.width - tp.width - 16.0),
        ),
        (anchor.dy - dir.dy * 18.0 - tp.height / 2.0).clamp(
          marginTop - 16.0,
          math.max(marginTop - 16.0, _paintSize.height - marginBottom + 8.0),
        ),
      );
      tp.paint(canvas, labelOffset);
    }
  }

  @override
  bool shouldRepaint(covariant StarMapPainter oldDelegate) {
    return oldDelegate.projection != projection ||
        oldDelegate.style != style ||
        oldDelegate.selectedStarId != selectedStarId ||
        oldDelegate.selectedTargetPosition != selectedTargetPosition ||
        oldDelegate.selectedTargetLabel != selectedTargetLabel ||
        oldDelegate.reticlePulse != reticlePulse ||
        oldDelegate.paintBackground != paintBackground ||
        oldDelegate.planetImages != planetImages ||
        oldDelegate.planetImagesById != planetImagesById ||
        oldDelegate.starSprites != starSprites ||
        oldDelegate.constellationImages != constellationImages ||
        oldDelegate.starPositions != starPositions ||
        oldDelegate.starHoppingStars != starHoppingStars ||
        oldDelegate.starHoppingPositions != starHoppingPositions ||
        oldDelegate.planets != planets ||
        oldDelegate.planetPositions != planetPositions ||
        oldDelegate.constellationPositions != constellationPositions ||
        oldDelegate.constellationBoundaryPositions !=
            constellationBoundaryPositions ||
        oldDelegate.deepSkyObjects != deepSkyObjects ||
        oldDelegate.deepSkyPositions != deepSkyPositions ||
        oldDelegate.asterisms != asterisms ||
        oldDelegate.activeMeteorShowers != activeMeteorShowers ||
        oldDelegate.meteorShowerPositions != meteorShowerPositions ||
        oldDelegate.milkyWayPlanePositions != milkyWayPlanePositions;
  }
}
