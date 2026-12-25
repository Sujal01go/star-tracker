import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app/theme.dart';
import '../rendering/star_rendering_style.dart';

/// Compact Alpine Slate tool rail with a collapsible chart-layers drawer so
/// the starfield stays unobstructed by default.
class SkyMapControls extends StatefulWidget {
  final StarRenderingStyle style;
  final bool isTrackingActive;
  final bool hasSensors;
  final VoidCallback onToggleTracking;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onToggleConstellations;
  final VoidCallback? onToggleConstellationArt;
  final VoidCallback? onToggleDeclutter;
  final VoidCallback onToggleGrid;
  final VoidCallback onToggleNightMode;
  final VoidCallback onResetView;

  const SkyMapControls({
    super.key,
    required this.style,
    required this.isTrackingActive,
    required this.hasSensors,
    required this.onToggleTracking,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onToggleConstellations,
    this.onToggleConstellationArt,
    this.onToggleDeclutter,
    required this.onToggleGrid,
    required this.onToggleNightMode,
    required this.onResetView,
  });

  @override
  State<SkyMapControls> createState() => _SkyMapControlsState();
}

class _SkyMapControlsState extends State<SkyMapControls> {
  bool _layersExpanded = false;

  void _tap(VoidCallback cb) {
    HapticFeedback.selectionClick();
    cb();
  }

  @override
  Widget build(BuildContext context) {
    final isNight = widget.style.nightMode;
    final railBg = isNight
        ? const Color(0xDC160404)
        : const Color(0xDC101318);
    final hairline = isNight
        ? const Color(0x38FF3B30)
        : AstroTrackColors.hairline;
    final activeColor = isNight
        ? const Color(0xFFFF453A)
        : AstroTrackColors.accent;
    final activeBg = isNight
        ? const Color(0x38FF3B30)
        : AstroTrackColors.accent.withValues(alpha: 0.14);
    final inactiveColor = isNight
        ? const Color(0xB3FF5E54)
        : AstroTrackColors.textPrimary.withValues(alpha: 0.88);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Primary rail: AR tracking & zenith reset
        _rail(
          backgroundColor: railBg,
          borderColor: hairline,
          children: [
            _railButton(
              icon: widget.isTrackingActive ? Icons.explore : Icons.touch_app,
              tooltip: widget.isTrackingActive
                  ? 'Tracking device orientation'
                  : 'Touch pan mode (tap for device tracking)',
              active: widget.isTrackingActive,
              activeColor: activeColor,
              activeBg: activeBg,
              inactiveColor: inactiveColor,
              onPressed: () => _tap(widget.onToggleTracking),
            ),
            _railDivider(hairline),
            _railButton(
              icon: Icons.my_location,
              tooltip: 'Look toward zenith',
              active: false,
              activeColor: activeColor,
              activeBg: activeBg,
              inactiveColor: inactiveColor,
              onPressed: () => _tap(widget.onResetView),
            ),
          ],
        ),

        const SizedBox(height: 8),

        // Zoom rail
        _rail(
          backgroundColor: railBg,
          borderColor: hairline,
          children: [
            _railButton(
              icon: Icons.add,
              tooltip: 'Zoom in',
              active: false,
              activeColor: activeColor,
              activeBg: activeBg,
              inactiveColor: inactiveColor,
              onPressed: () => _tap(widget.onZoomIn),
            ),
            _railDivider(hairline),
            _railButton(
              icon: Icons.remove,
              tooltip: 'Zoom out',
              active: false,
              activeColor: activeColor,
              activeBg: activeBg,
              inactiveColor: inactiveColor,
              onPressed: () => _tap(widget.onZoomOut),
            ),
          ],
        ),

        const SizedBox(height: 8),

        // Collapsible chart layers rail
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 42,
            decoration: BoxDecoration(
              color: railBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _layersExpanded
                    ? activeColor.withValues(alpha: 0.45)
                    : hairline,
                width: 0.75,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _railButton(
                  icon: _layersExpanded ? Icons.close : Icons.layers_outlined,
                  tooltip: _layersExpanded ? 'Hide layers' : 'Sky layers',
                  active: _layersExpanded,
                  activeColor: activeColor,
                  activeBg: activeBg,
                  inactiveColor: inactiveColor,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _layersExpanded = !_layersExpanded);
                  },
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: _layersExpanded
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _railDivider(hairline),
                            _railButton(
                              icon: Icons.hub_outlined,
                              tooltip: 'Toggle constellation lines',
                              active: widget.style.showConstellationLines,
                              activeColor: activeColor,
                              activeBg: activeBg,
                              inactiveColor: inactiveColor,
                              onPressed: () =>
                                  _tap(widget.onToggleConstellations),
                            ),
                            if (widget.onToggleConstellationArt != null) ...[
                              _railDivider(hairline),
                              _railButton(
                                icon: Icons.auto_awesome,
                                tooltip: 'Toggle constellation artwork',
                                active: widget.style.showConstellationArt,
                                activeColor: activeColor,
                                activeBg: activeBg,
                                inactiveColor: inactiveColor,
                                onPressed: () =>
                                    _tap(widget.onToggleConstellationArt!),
                              ),
                            ],
                            if (widget.onToggleDeclutter != null) ...[
                              _railDivider(hairline),
                              _railButton(
                                icon: widget.style.hideLeastFamousStars
                                    ? Icons.filter_alt
                                    : Icons.filter_alt_off,
                                tooltip: widget.style.hideLeastFamousStars
                                    ? 'Decluttered: bright stars'
                                    : 'All stars visible',
                                active: widget.style.hideLeastFamousStars,
                                activeColor: activeColor,
                                activeBg: activeBg,
                                inactiveColor: inactiveColor,
                                onPressed: () =>
                                    _tap(widget.onToggleDeclutter!),
                              ),
                            ],
                            _railDivider(hairline),
                            _railButton(
                              icon: Icons.grid_4x4,
                              tooltip: 'Toggle celestial grid',
                              active: widget.style.showCelestialGrid,
                              activeColor: activeColor,
                              activeBg: activeBg,
                              inactiveColor: inactiveColor,
                              onPressed: () => _tap(widget.onToggleGrid),
                            ),
                            _railDivider(hairline),
                            _railButton(
                              icon: Icons.wb_twilight,
                              tooltip: 'Toggle red night-vision mode',
                              active: isNight,
                              activeColor: isNight
                                  ? const Color(0xFFFF6B63)
                                  : activeColor,
                              activeBg: isNight
                                  ? const Color(0x55AA1111)
                                  : activeBg,
                              inactiveColor: inactiveColor,
                              onPressed: () => _tap(widget.onToggleNightMode),
                            ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _rail({
    required Color backgroundColor,
    required Color borderColor,
    required List<Widget> children,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 42,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 0.75),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }

  Widget _railDivider(Color color) => Container(height: 0.6, color: color);

  Widget _railButton({
    required IconData icon,
    required String tooltip,
    required bool active,
    required Color activeColor,
    required Color activeBg,
    required Color inactiveColor,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? activeBg : Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 42,
            height: 40,
            child: Icon(
              icon,
              color: active ? activeColor : inactiveColor,
              size: 18.5,
            ),
          ),
        ),
      ),
    );
  }
}
