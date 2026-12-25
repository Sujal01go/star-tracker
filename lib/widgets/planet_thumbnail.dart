import 'package:flutter/material.dart';
import '../models/planet.dart';
import '../services/planet_data_service.dart';

/// Renders a planet image without decorative halo effects.
class PlanetThumbnail extends StatelessWidget {
  final String? planetId;
  final String? planetName;
  final PlanetType? planetType;
  final double size;
  final String? heroTag;

  const PlanetThumbnail({
    super.key,
    this.planetId,
    this.planetName,
    this.planetType,
    this.size = 56.0,
    this.heroTag,
  }) : assert(
         planetId != null || planetName != null || planetType != null,
         'One of planetId, planetName, or planetType must be supplied',
       );

  @override
  Widget build(BuildContext context) {
    final String assetPath =
        (planetId != null && planetType != null
            ? PlanetDataService.getOptionalAssetForBody(planetId!, planetType!)
            : null) ??
        (planetType != null
            ? PlanetDataService.getAssetForType(planetType!)
            : PlanetDataService.getAssetForName(planetName!));

    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final decodePx = (size * dpr).round().clamp(48, 512);

    Widget imageWidget = Image.asset(
      assetPath,
      width: size,
      height: size,
      cacheWidth: decodePx,
      cacheHeight: decodePx,
      filterQuality: size >= 120 ? FilterQuality.high : FilterQuality.medium,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) {
        // A restrained shaded sphere keeps missing artwork legible.
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: const Alignment(-0.35, -0.35),
              radius: 0.9,
              colors: _fallbackColors(planetType),
            ),
          ),
        );
      },
    );

    if (heroTag != null) {
      imageWidget = Hero(tag: heroTag!, child: imageWidget);
    }

    return SizedBox(
      width: size,
      height: size,
      child: Center(child: imageWidget),
    );
  }

  List<Color> _fallbackColors(PlanetType? type) {
    final palette = switch (type) {
      PlanetType.sun => const [
        Color(0xFFE4BF78),
        Color(0xFF986C3B),
        Color(0xFF211B18),
      ],
      PlanetType.moon => const [
        Color(0xFFD4D1C7),
        Color(0xFF777D82),
        Color(0xFF202731),
      ],
      PlanetType.mars => const [
        Color(0xFFC18472),
        Color(0xFF784C43),
        Color(0xFF211B20),
      ],
      PlanetType.jupiter || PlanetType.saturn => const [
        Color(0xFFD6C29E),
        Color(0xFF927B5E),
        Color(0xFF211B20),
      ],
      _ => const [Color(0xFFA0C6C2), Color(0xFF547A7C), Color(0xFF1D2730)],
    };
    return palette;
  }
}
