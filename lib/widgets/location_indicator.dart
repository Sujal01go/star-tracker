import 'package:flutter/material.dart';
import '../app/theme.dart';
import '../models/observer_location.dart';
import '../rendering/star_rendering_style.dart';

/// Sleek Alpine Slate top bar location chip.
class LocationIndicator extends StatelessWidget {
  final ObserverLocation location;
  final StarRenderingStyle style;
  final VoidCallback onTap;

  const LocationIndicator({
    super.key,
    required this.location,
    required this.style,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isNight = style.nightMode;
    final bg = isNight
        ? const Color(0xDC160404)
        : const Color(0xDC101318);
    final border = isNight
        ? const Color(0x38FF3B30)
        : AstroTrackColors.hairline;
    final textPrimary = style.textColor;
    final textMuted = isNight
        ? const Color(0x99FF6B63)
        : AstroTrackColors.textMuted;

    final latStr = location.latitude >= 0
        ? '${location.latitude.toStringAsFixed(1)}°N'
        : '${(-location.latitude).toStringAsFixed(1)}°S';

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: border, width: 0.75),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 14,
                color: isNight ? const Color(0xFFFF453A) : AstroTrackColors.accent,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${location.name}  ·  $latStr',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AstroTrackType.tabular,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 3),
              Icon(Icons.keyboard_arrow_down, size: 15, color: textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
