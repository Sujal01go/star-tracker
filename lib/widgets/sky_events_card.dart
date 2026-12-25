import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import '../astronomy/sky_events_calculator.dart';

enum _EventFilter {
  all('All'),
  moon('Moon'),
  planets('Planets'),
  meteors('Meteors');

  final String label;
  const _EventFilter(this.label);
}

/// Offline chronological calendar of upcoming Moon phases, planetary
/// conjunctions, oppositions, greatest elongations, and meteor shower peaks.
class SkyEventsCard extends StatefulWidget {
  final List<SkyEvent>? events;
  final bool loading;
  final DateTime referenceUtc;
  final ValueChanged<SkyEvent> onSelectEvent;

  const SkyEventsCard({
    super.key,
    required this.events,
    required this.loading,
    required this.referenceUtc,
    required this.onSelectEvent,
  });

  @override
  State<SkyEventsCard> createState() => _SkyEventsCardState();
}

class _SkyEventsCardState extends State<SkyEventsCard> {
  _EventFilter _filter = _EventFilter.all;
  bool _expanded = false;

  List<SkyEvent> _filtered(List<SkyEvent> all) {
    return switch (_filter) {
      _EventFilter.all => all,
      _EventFilter.moon =>
        all.where((e) => e.kind == SkyEventKind.moonPhase).toList(),
      _EventFilter.planets => all
          .where(
            (e) =>
                e.kind == SkyEventKind.conjunction ||
                e.kind == SkyEventKind.opposition ||
                e.kind == SkyEventKind.elongation,
          )
          .toList(),
      _EventFilter.meteors =>
        all.where((e) => e.kind == SkyEventKind.meteorShower).toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.events ?? const <SkyEvent>[];
    final items = _filtered(all);
    final visible = _expanded ? items : items.take(5).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Upcoming sky events',
          style: TextStyle(
            color: AstroTrackColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'Moon phases, conjunctions & meteor peaks · Offline',
          style: TextStyle(
            color: AstroTrackColors.textMuted,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),

        // Hairline segmented filter bar
        Container(
          height: 36,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: AstroTrackColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
          ),
          child: Row(
            children: _EventFilter.values.map((filter) {
              final selected = filter == _filter;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (filter != _filter) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _filter = filter;
                        _expanded = false;
                      });
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: selected
                          ? AstroTrackColors.surfaceRaised
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(7),
                      border: selected
                          ? Border.all(
                              color: AstroTrackColors.accent.withValues(
                                alpha: 0.25,
                              ),
                              width: 0.7,
                            )
                          : null,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      filter.label,
                      style: TextStyle(
                        color: selected
                            ? AstroTrackColors.textPrimary
                            : AstroTrackColors.textMuted,
                        fontSize: 11.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),

        if (widget.loading && all.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'Computing upcoming sky events…',
                style: TextStyle(
                  color: AstroTrackColors.textMuted,
                  fontSize: 12.5,
                ),
              ),
            ),
          )
        else if (visible.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AstroTrackColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
            ),
            child: const Text(
              'No events in this category over the next 60 days.',
              style: TextStyle(
                color: AstroTrackColors.textMuted,
                fontSize: 12.5,
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            decoration: BoxDecoration(
              color: AstroTrackColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
            ),
            child: Column(
              children: [
                for (var i = 0; i < visible.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      thickness: 0.6,
                      color: AstroTrackColors.hairline,
                    ),
                  _EventRow(
                    event: visible[i],
                    referenceUtc: widget.referenceUtc,
                    onTap: () => widget.onSelectEvent(visible[i]),
                  ),
                ],
              ],
            ),
          ),

        if (items.length > 5) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => setState(() => _expanded = !_expanded),
              child: Text(
                _expanded ? 'Show less' : 'Show all ${items.length} events',
                style: const TextStyle(
                  color: AstroTrackColors.accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _EventRow extends StatelessWidget {
  final SkyEvent event;
  final DateTime referenceUtc;
  final VoidCallback onTap;

  const _EventRow({
    required this.event,
    required this.referenceUtc,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (Color accent, IconData icon) = switch (event.kind) {
      SkyEventKind.moonPhase => (
        AstroTrackColors.accent,
        Icons.brightness_2_outlined,
      ),
      SkyEventKind.conjunction => (
        AstroTrackColors.amber,
        Icons.join_inner_outlined,
      ),
      SkyEventKind.opposition => (
        AstroTrackColors.amber,
        Icons.wb_sunny_outlined,
      ),
      SkyEventKind.elongation => (
        AstroTrackColors.amber,
        Icons.open_in_full_outlined,
      ),
      SkyEventKind.meteorShower => (
        AstroTrackColors.live,
        Icons.auto_awesome_outlined,
      ),
    };

    final local = event.eventTimeUtc.toLocal();
    final dateText = _formatDateShort(local);
    final countdown = _formatCountdown(event.eventTimeUtc, referenceUtc);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: accent.withValues(alpha: 0.28),
                  width: 0.65,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 16, color: accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AstroTrackColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1.5),
                  Text(
                    event.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AstroTrackColors.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  countdown,
                  style: TextStyle(
                    color: event.highlight
                        ? accent
                        : AstroTrackColors.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AstroTrackType.tabular,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  dateText,
                  style: const TextStyle(
                    color: AstroTrackColors.textMuted,
                    fontSize: 10.5,
                    fontFeatures: AstroTrackType.tabular,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDateShort(DateTime local) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[local.month - 1]} ${local.day}';
  }

  static String _formatCountdown(DateTime eventUtc, DateTime refUtc) {
    final diff = eventUtc.difference(refUtc);
    if (diff.inHours < 1) return 'Now';
    if (diff.inHours < 24) return 'In ${diff.inHours}h';
    final days = (diff.inHours / 24.0).round();
    if (days <= 1) return 'Tomorrow';
    return 'In ${days}d';
  }
}
