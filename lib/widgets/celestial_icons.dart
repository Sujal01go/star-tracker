import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/star_catalogue_repository.dart';
import '../models/constellation.dart';
import '../models/planet.dart';
import '../services/planet_data_service.dart';

/// Renders a bespoke icon for every Solar System body — photorealistic PNG
/// sprites for major worlds and minor bodies with bundled imagery, with a
/// vector-painted fallback when night-vision mode is active or an asset is unavailable.
class PlanetIcon extends StatelessWidget {
  final Planet planet;
  final double size;
  final bool nightMode;

  const PlanetIcon({
    super.key,
    required this.planet,
    this.size = 34.0,
    this.nightMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final assetPath = PlanetDataService.getOptionalAssetForBody(
      planet.id,
      planet.type,
    );
    final fallback = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _BodyVectorIconPainter(
          id: planet.id.toUpperCase(),
          type: planet.type,
          color: nightMode ? const Color(0xFFFF453A) : planet.baseColor,
          nightMode: nightMode,
        ),
      ),
    );

    if (!nightMode && assetPath != null) {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
      final decodePx = (size * dpr).round().clamp(48, 512);
      return SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          assetPath,
          width: size,
          height: size,
          cacheWidth: decodePx,
          cacheHeight: decodePx,
          filterQuality: size >= 120 ? FilterQuality.high : FilterQuality.medium,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }

    return fallback;
  }
}

class _BodyVectorIconPainter extends CustomPainter {
  final String id;
  final PlanetType type;
  final Color color;
  final bool nightMode;

  const _BodyVectorIconPainter({
    required this.id,
    required this.type,
    required this.color,
    required this.nightMode,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide * 0.36;

    // Subtle dark slate backing ring for crisp separation on any surface
    canvas.drawCircle(
      c,
      size.shortestSide * 0.46,
      Paint()
        ..color = nightMode
            ? const Color(0xFF1F0606)
            : AstroTrackColors.surfaceMuted,
    );

    if (type == PlanetType.comet || id == 'HALLEY') {
      _drawComet(canvas, c, size.shortestSide);
      return;
    }

    if (type == PlanetType.asteroid) {
      _drawAsteroid(canvas, c, r);
      return;
    }

    if (type == PlanetType.galileanMoon) {
      _drawGalileanMoon(canvas, c, r);
      return;
    }

    if (type == PlanetType.dwarfPlanet || id == 'HAU' || id == 'ERI' || id == 'MAK') {
      _drawDwarfPlanet(canvas, c, r);
      return;
    }

    // Night-vision or fallback shaded celestial sphere
    if (type == PlanetType.saturn) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(-0.35);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: r * 2.5, height: r * 0.72),
        Paint()
          ..color = color.withValues(alpha: 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.shortestSide * 0.06,
      );
      canvas.restore();
    }

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 1.0,
          colors: [
            Color.lerp(color, Colors.white, 0.35)!,
            color,
            Color.lerp(color, Colors.black, 0.65)!,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  void _drawComet(Canvas canvas, Offset c, double s) {
    final head = Offset(c.dx - s * 0.14, c.dy + s * 0.12);
    final tailEnd = Offset(c.dx + s * 0.32, c.dy - s * 0.28);

    // Swept translucent ion tail
    final tailPath = Path()
      ..moveTo(head.dx - s * 0.04, head.dy - s * 0.07)
      ..lineTo(tailEnd.dx, tailEnd.dy)
      ..lineTo(head.dx + s * 0.08, head.dy + s * 0.05)
      ..close();
    canvas.drawPath(
      tailPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [
            color.withValues(alpha: 0.75),
            color.withValues(alpha: 0.06),
          ],
        ).createShader(Rect.fromPoints(head, tailEnd)),
    );

    // Secondary narrow dust streak
    canvas.drawLine(
      head,
      Offset(c.dx + s * 0.28, c.dy - s * 0.14),
      Paint()
        ..color = (nightMode ? color : AstroTrackColors.textPrimary).withValues(
          alpha: 0.32,
        )
        ..strokeWidth = s * 0.035
        ..strokeCap = StrokeCap.round,
    );

    // Glowing icy coma & bright nucleus
    canvas.drawCircle(
      head,
      s * 0.13,
      Paint()..color = color.withValues(alpha: 0.32),
    );
    canvas.drawCircle(
      head,
      s * 0.075,
      Paint()..color = nightMode ? color : AstroTrackColors.textPrimary,
    );
  }

  void _drawAsteroid(Canvas canvas, Offset c, double r) {
    // Organic rocky polygon with craters
    final path = Path()
      ..moveTo(c.dx - r * 0.85, c.dy - r * 0.25)
      ..lineTo(c.dx - r * 0.32, c.dy - r * 0.90)
      ..lineTo(c.dx + r * 0.55, c.dy - r * 0.72)
      ..lineTo(c.dx + r * 0.92, c.dy - r * 0.08)
      ..lineTo(c.dx + r * 0.62, c.dy + r * 0.75)
      ..lineTo(c.dx - r * 0.18, c.dy + r * 0.88)
      ..lineTo(c.dx - r * 0.82, c.dy + r * 0.45)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 1.1,
          colors: [
            Color.lerp(color, Colors.white, 0.22)!,
            color,
            Color.lerp(color, Colors.black, 0.72)!,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: nightMode ? 0.12 : 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7,
    );

    // Two subtle crater indentations
    final craterPaint = Paint()..color = Colors.black.withValues(alpha: 0.28);
    canvas.drawCircle(c + Offset(-r * 0.22, -r * 0.12), r * 0.20, craterPaint);
    canvas.drawCircle(c + Offset(r * 0.28, r * 0.22), r * 0.14, craterPaint);
  }

  void _drawGalileanMoon(Canvas canvas, Offset c, double r) {
    // Subtle Jupiter orbital arc behind the moon
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 1.18),
      -math.pi * 0.78,
      math.pi * 1.15,
      false,
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );

    final mr = r * 0.78;
    canvas.drawCircle(
      c,
      mr,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.4, -0.4),
          radius: 1.0,
          colors: [
            Color.lerp(color, Colors.white, 0.38)!,
            color,
            Color.lerp(color, Colors.black, 0.65)!,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: mr)),
    );

    // Surface accent unique to each Galilean moon
    if (id == 'EUROPA') {
      canvas.drawLine(
        c + Offset(-mr * 0.55, -mr * 0.2),
        c + Offset(mr * 0.55, mr * 0.28),
        Paint()
          ..color = (nightMode ? color : const Color(0xFFA07860)).withValues(
            alpha: 0.48,
          )
          ..strokeWidth = 0.8,
      );
    } else if (id == 'IO') {
      canvas.drawCircle(
        c + Offset(mr * 0.15, -mr * 0.12),
        mr * 0.18,
        Paint()..color = const Color(0xFF703210).withValues(alpha: 0.45),
      );
    } else if (id == 'CALLISTO') {
      canvas.drawCircle(
        c + Offset(-mr * 0.18, mr * 0.18),
        mr * 0.14,
        Paint()..color = Colors.white.withValues(alpha: 0.28),
      );
    }
  }

  void _drawDwarfPlanet(Canvas canvas, Offset c, double r) {
    final isHaumea = id == 'HAU';
    if (isHaumea) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(-0.42);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: r * 2.25, height: r * 0.62),
        Paint()
          ..color = color.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );
      canvas.restore();
    }

    final rx = isHaumea ? r * 0.95 : r * 0.86;
    final ry = isHaumea ? r * 0.66 : r * 0.86;
    final oval = Rect.fromCenter(center: c, width: rx * 2, height: ry * 2);
    canvas.drawOval(
      oval,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 1.0,
          colors: [
            Color.lerp(color, Colors.white, 0.35)!,
            color,
            Color.lerp(color, Colors.black, 0.68)!,
          ],
        ).createShader(oval),
    );
  }

  @override
  bool shouldRepaint(covariant _BodyVectorIconPainter oldDelegate) =>
      oldDelegate.id != id ||
      oldDelegate.type != type ||
      oldDelegate.color != color ||
      oldDelegate.nightMode != nightMode;
}

/// Crisp 4-point optical star glyph tinted by spectral color and scaled by magnitude.
class StarGlyphIcon extends StatelessWidget {
  final Color color;
  final double apparentMagnitude;
  final double size;
  final bool nightMode;

  const StarGlyphIcon({
    super.key,
    required this.color,
    this.apparentMagnitude = 1.5,
    this.size = 34.0,
    this.nightMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = nightMode ? const Color(0xFFFF453A) : color;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _StarGlyphPainter(
          color: effectiveColor,
          magnitude: apparentMagnitude,
          nightMode: nightMode,
        ),
      ),
    );
  }
}

class _StarGlyphPainter extends CustomPainter {
  final Color color;
  final double magnitude;
  final bool nightMode;

  const _StarGlyphPainter({
    required this.color,
    required this.magnitude,
    required this.nightMode,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final s = size.shortestSide;
    final brightness = ((5.5 - magnitude) / 6.5).clamp(0.32, 1.0);
    final arm = s * (0.24 + 0.19 * brightness);
    final waist = s * (0.045 + 0.03 * brightness);

    // Subtle dark backing circle for consistent alignment in lists
    canvas.drawCircle(
      c,
      s * 0.45,
      Paint()
        ..color = nightMode
            ? const Color(0xFF1F0606)
            : AstroTrackColors.surfaceMuted,
    );

    // Faint optical halo
    canvas.drawCircle(
      c,
      arm * 0.85,
      Paint()..color = color.withValues(alpha: 0.14 * brightness),
    );

    // Crisp 4-point diffraction star polygon
    final path = Path()
      ..moveTo(c.dx, c.dy - arm)
      ..lineTo(c.dx + waist, c.dy - waist)
      ..lineTo(c.dx + arm, c.dy)
      ..lineTo(c.dx + waist, c.dy + waist)
      ..lineTo(c.dx, c.dy + arm)
      ..lineTo(c.dx - waist, c.dy + waist)
      ..lineTo(c.dx - arm, c.dy)
      ..lineTo(c.dx - waist, c.dy - waist)
      ..close();
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.95));

    // White-hot optical center
    canvas.drawCircle(
      c,
      s * (0.06 + 0.03 * brightness),
      Paint()
        ..color = (nightMode ? const Color(0xFFFFB4AE) : Colors.white)
            .withValues(alpha: 0.92),
    );
  }

  @override
  bool shouldRepaint(covariant _StarGlyphPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.magnitude != magnitude ||
      oldDelegate.nightMode != nightMode;
}

/// True miniature star-pattern emblem drawn directly from a constellation's
/// real star-to-star line geometry inside an Alpine Slate rounded tile.
class ConstellationIcon extends StatelessWidget {
  final Constellation constellation;
  final StarCatalogueRepository starRepository;
  final double size;
  final bool nightMode;

  const ConstellationIcon({
    super.key,
    required this.constellation,
    required this.starRepository,
    this.size = 34.0,
    this.nightMode = false,
  });

  @override
  Widget build(BuildContext context) {
    final segments = <(Offset, Offset)>[];
    final points = <String, Offset>{};
    final cosRefDec = math.cos(constellation.centerDec * math.pi / 180.0).abs().clamp(0.18, 1.0);

    for (final line in constellation.lines) {
      final s1 = starRepository.getStarById(line.starId1);
      final s2 = starRepository.getStarById(line.starId2);
      if (s1 == null || s2 == null) continue;

      // Wrap RA difference across 0°/360° seam relative to constellation center.
      double projectRa(double ra) {
        var dRa = ra - constellation.centerRa;
        if (dRa > 180.0) dRa -= 360.0;
        if (dRa < -180.0) dRa += 360.0;
        // East (higher RA) appears to the left on the sky chart.
        return -dRa * cosRefDec;
      }

      final p1 = Offset(projectRa(s1.rightAscension), -s1.declination);
      final p2 = Offset(projectRa(s2.rightAscension), -s2.declination);
      points[s1.id] = p1;
      points[s2.id] = p2;
      segments.add((p1, p2));
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: nightMode
            ? const Color(0xFF1F0606)
            : AstroTrackColors.surfaceMuted,
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(
          color: nightMode
              ? const Color(0x40FF3B30)
              : AstroTrackColors.hairline,
          width: 0.75,
        ),
      ),
      child: CustomPaint(
        painter: _ConstellationPatternPainter(
          segments: segments,
          vertices: points.values.toList(growable: false),
          lineColor: nightMode
              ? const Color(0xCCFF453A)
              : AstroTrackColors.accent,
          starColor: nightMode
              ? const Color(0xFFFFB4AE)
              : AstroTrackColors.textPrimary,
        ),
      ),
    );
  }
}

class _ConstellationPatternPainter extends CustomPainter {
  final List<(Offset, Offset)> segments;
  final List<Offset> vertices;
  final Color lineColor;
  final Color starColor;

  const _ConstellationPatternPainter({
    required this.segments,
    required this.vertices,
    required this.lineColor,
    required this.starColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (vertices.isEmpty || segments.isEmpty) {
      // Minimal geometric 3-star fallback if constellation has no line data.
      final p1 = Offset(size.width * 0.28, size.height * 0.68);
      final p2 = Offset(size.width * 0.52, size.height * 0.34);
      final p3 = Offset(size.width * 0.74, size.height * 0.56);
      final lp = Paint()
        ..color = lineColor
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p1, p2, lp);
      canvas.drawLine(p2, p3, lp);
      final sp = Paint()..color = starColor;
      canvas.drawCircle(p1, 1.6, sp);
      canvas.drawCircle(p2, 2.0, sp);
      canvas.drawCircle(p3, 1.6, sp);
      return;
    }

    var minX = vertices.first.dx;
    var maxX = minX;
    var minY = vertices.first.dy;
    var maxY = minY;
    for (final v in vertices) {
      if (v.dx < minX) minX = v.dx;
      if (v.dx > maxX) maxX = v.dx;
      if (v.dy < minY) minY = v.dy;
      if (v.dy > maxY) maxY = v.dy;
    }

    final spanX = math.max(maxX - minX, 1e-4);
    final spanY = math.max(maxY - minY, 1e-4);
    final padding = size.shortestSide * 0.20;
    final availW = size.width - padding * 2;
    final availH = size.height - padding * 2;
    final scale = math.min(availW / spanX, availH / spanY);
    final centerX = (minX + maxX) / 2.0;
    final centerY = (minY + maxY) / 2.0;

    Offset mapPoint(Offset p) => Offset(
      (size.width / 2.0) + (p.dx - centerX) * scale,
      (size.height / 2.0) + (p.dy - centerY) * scale,
    );

    final linePaint = Paint()
      ..color = lineColor.withValues(alpha: 0.78)
      ..strokeWidth = 1.05
      ..strokeCap = StrokeCap.round;
    for (final (a, b) in segments) {
      canvas.drawLine(mapPoint(a), mapPoint(b), linePaint);
    }

    final starPaint = Paint()..color = starColor;
    for (final v in vertices) {
      canvas.drawCircle(mapPoint(v), 1.45, starPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ConstellationPatternPainter oldDelegate) =>
      oldDelegate.segments != segments ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.starColor != starColor;
}
