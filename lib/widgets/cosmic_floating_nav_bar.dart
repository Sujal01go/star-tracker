import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';

/// Four primary observing spaces shown in a sleek Alpine Slate floating dock
/// with a fluid sliding active capsule.
class CosmicNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const CosmicNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

class CosmicPrimaryNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<CosmicNavItem> items;

  const CosmicPrimaryNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final count = items.length;
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * currentIndex / (count - 1));

    return RepaintBoundary(
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Container(
            height: 60,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: AstroTrackColors.surface.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AstroTrackColors.hairline, width: 0.8),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x77000000),
                  blurRadius: 20,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Stack(
              children: [
                // Sliding active capsule behind the active destination
                AnimatedAlign(
                  duration: const Duration(milliseconds: 210),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment(alignX, 0),
                  child: FractionallySizedBox(
                    widthFactor: 1.0 / count,
                    heightFactor: 1.0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AstroTrackColors.surfaceRaised,
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(
                          color: AstroTrackColors.accent.withValues(alpha: 0.2),
                          width: 0.75,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var index = 0; index < count; index++)
                      Expanded(
                        child: _Destination(
                          item: items[index],
                          selected: currentIndex == index,
                          onTap: () {
                            if (index != currentIndex) {
                              HapticFeedback.selectionClick();
                            }
                            onTap(index);
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Destination extends StatelessWidget {
  final CosmicNavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _Destination({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final iconColor = selected
        ? AstroTrackColors.textPrimary
        : AstroTrackColors.textMuted;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(17),
          splashColor: AstroTrackColors.accentSoft,
          highlightColor: Colors.transparent,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: selected ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: Icon(
                  selected ? item.activeIcon : item.icon,
                  size: 20,
                  color: iconColor,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected
                      ? AstroTrackColors.textPrimary
                      : AstroTrackColors.textMuted,
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
