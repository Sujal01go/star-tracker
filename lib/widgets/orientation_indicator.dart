import 'package:flutter/material.dart';
import '../app/theme.dart';
import '../rendering/star_rendering_style.dart';
import '../sensors/heading_calibration.dart';
import 'observatory_motion.dart';

/// Minimal Alpine Slate telemetry readout showing Az, Alt, FOV, and live state.
class OrientationIndicator extends StatelessWidget {
  final double azimuth;
  final double altitude;
  final double? fieldOfView;
  final bool isTracking;
  final SensorAccuracy accuracy;
  final StarRenderingStyle style;
  final VoidCallback onTap;

  const OrientationIndicator({
    super.key,
    required this.azimuth,
    required this.altitude,
    this.fieldOfView,
    required this.isTracking,
    required this.accuracy,
    required this.style,
    required this.onTap,
  });

  String _cardinal(double az) {
    const list = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    final idx = ((az + 22.5) / 45.0).floor() % 8;
    return list[idx];
  }

  Color _accuracyColor() {
    switch (accuracy) {
      case SensorAccuracy.high:
        return AstroTrackColors.live;
      case SensorAccuracy.medium:
        return AstroTrackColors.amber;
      case SensorAccuracy.low:
      case SensorAccuracy.unreliable:
        return AstroTrackColors.danger;
    }
  }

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
    final dotColor = isNight
        ? const Color(0xFFFF3B30)
        : (isTracking ? _accuracyColor() : AstroTrackColors.textMuted);

    final fovText = fieldOfView != null
        ? '  ·  ${fieldOfView!.round()}° FOV'
        : '';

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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LivePulseDot(
                color: dotColor,
                size: 5.5,
                active: isTracking,
              ),
              const SizedBox(width: 6),
              Text(
                '${azimuth.round() % 360}° ${_cardinal(azimuth)}  ·  ALT ${altitude.round()}°$fovText',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  fontFeatures: AstroTrackType.tabular,
                ),
              ),
              if (fieldOfView != null && fieldOfView! <= 30.0) ...[
                const SizedBox(width: 6),
                Text(
                  'HOP',
                  style: TextStyle(
                    color: isNight
                        ? const Color(0xFFFF6B63)
                        : AstroTrackColors.accent,
                    fontSize: 9.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
              ],
              if (isTracking) ...[
                const SizedBox(width: 6),
                Text(
                  'LIVE',
                  style: TextStyle(
                    color: isNight
                        ? const Color(0xFFFF453A)
                        : AstroTrackColors.amber,
                    fontSize: 9.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
