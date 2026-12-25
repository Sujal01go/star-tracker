import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import '../astronomy/planet_visibility.dart';
import 'observatory_motion.dart';
import 'planet_thumbnail.dart';

/// Human-friendly visibility summary shared by both the Planet timings list
/// and each planet's Details screen.
class PlanetVisibilityStatus {
  final bool isVisibleNow;
  final bool isAboveHorizonNow;
  final String badgeText;
  final String timingLine;
  final String? remainingText;
  final Color accentColor;

  const PlanetVisibilityStatus({
    required this.isVisibleNow,
    required this.isAboveHorizonNow,
    required this.badgeText,
    required this.timingLine,
    this.remainingText,
    required this.accentColor,
  });

  static PlanetVisibilityStatus describe(
    BuildContext context,
    PlanetVisibilityWindow window,
    DateTime nowUtc, {
    bool darkSkyOnly = true,
  }) {
    final activeDark = window.darkSkyIntervals
        .where((i) => i.contains(nowUtc) || i.startsAtWindowEdge)
        .firstOrNull;
    final activeHorizon = window.horizonIntervals
        .where((i) => i.contains(nowUtc) || i.startsAtWindowEdge)
        .firstOrNull;

    if (window.isVisibleNowDarkSky && activeDark != null) {
      final endLabel = activeDark.endsAtWindowEdge
          ? 'next 24h'
          : _formatTime(context, activeDark.endUtc);
      final left = _formatDurationShort(activeDark.endUtc.difference(nowUtc));
      return PlanetVisibilityStatus(
        isVisibleNow: true,
        isAboveHorizonNow: true,
        badgeText: 'VISIBLE NOW',
        timingLine: activeDark.endsAtWindowEdge
            ? 'Visible for the next 24h'
            : 'Visible until $endLabel',
        remainingText: activeDark.endsAtWindowEdge ? null : '$left left',
        accentColor: AstroTrackColors.live,
      );
    }

    if (!darkSkyOnly && window.isAboveHorizonNow && activeHorizon != null) {
      final endLabel = activeHorizon.endsAtWindowEdge
          ? 'next 24h'
          : _formatTime(context, activeHorizon.endUtc);
      final left = _formatDurationShort(
        activeHorizon.endUtc.difference(nowUtc),
      );
      return PlanetVisibilityStatus(
        isVisibleNow: false,
        isAboveHorizonNow: true,
        badgeText: 'ABOVE HORIZON',
        timingLine: activeHorizon.endsAtWindowEdge
            ? 'Above horizon for next 24h'
            : 'Above horizon until $endLabel',
        remainingText: activeHorizon.endsAtWindowEdge ? null : '$left left',
        accentColor: AstroTrackColors.amber,
      );
    }

    final intervals = window.intervalsFor(darkSkyOnly: darkSkyOnly);
    if (intervals.isNotEmpty) {
      final next = intervals.first;
      final wait = next.startUtc.difference(nowUtc);
      final range = _formatSpan(context, next);
      return PlanetVisibilityStatus(
        isVisibleNow: false,
        isAboveHorizonNow: window.isAboveHorizonNow,
        badgeText: window.isAboveHorizonNow ? 'DAYLIGHT' : 'RISES LATER',
        timingLine: range,
        remainingText: wait.inMinutes > 0
            ? 'In ${_formatDurationShort(wait)}'
            : null,
        accentColor: AstroTrackColors.amber,
      );
    }

    if (darkSkyOnly && window.horizonIntervals.isNotEmpty) {
      final first = window.horizonIntervals.first;
      return PlanetVisibilityStatus(
        isVisibleNow: false,
        isAboveHorizonNow: window.isAboveHorizonNow,
        badgeText: 'DAYTIME ONLY',
        timingLine: _formatSpan(context, first),
        remainingText: 'Sun is up',
        accentColor: AstroTrackColors.textMuted,
      );
    }

    return const PlanetVisibilityStatus(
      isVisibleNow: false,
      isAboveHorizonNow: false,
      badgeText: 'NOT VISIBLE',
      timingLine: 'Below horizon (next 24h)',
      remainingText: null,
      accentColor: AstroTrackColors.textMuted,
    );
  }
}

/// Clean 24-hour visibility schedule showing ALL Solar System bodies (Moon and
/// every planet) with exact "visible until" / "from – to" times and a clear
/// visual timeline bar.
class PlanetVisibilityTimeline extends StatefulWidget {
  final PlanetVisibilitySchedule schedule;
  final ValueChanged<String>? onSelectPlanet;

  const PlanetVisibilityTimeline({
    super.key,
    required this.schedule,
    this.onSelectPlanet,
  });

  @override
  State<PlanetVisibilityTimeline> createState() =>
      _PlanetVisibilityTimelineState();
}

class _PlanetVisibilityTimelineState extends State<PlanetVisibilityTimeline> {
  bool _darkSkyOnly = true;

  @override
  Widget build(BuildContext context) {
    final schedule = widget.schedule;
    final sorted = [...schedule.planets]
      ..sort((a, b) {
        final aNow = _darkSkyOnly ? a.isVisibleNowDarkSky : a.isAboveHorizonNow;
        final bNow = _darkSkyOnly ? b.isVisibleNowDarkSky : b.isAboveHorizonNow;
        if (aNow != bNow) return aNow ? -1 : 1;

        final aIntervals = a.intervalsFor(darkSkyOnly: _darkSkyOnly);
        final bIntervals = b.intervalsFor(darkSkyOnly: _darkSkyOnly);
        if (aIntervals.isEmpty != bIntervals.isEmpty) {
          return aIntervals.isEmpty ? 1 : -1;
        }
        if (aIntervals.isNotEmpty && bIntervals.isNotEmpty) {
          return aIntervals.first.startUtc.compareTo(
            bIntervals.first.startUtc,
          );
        }
        return b.peakAltitude.compareTo(a.peakAltitude);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Planet timings', style: AstroTrackType.sectionTitle),
            ),
            _CompactToggle(
              darkSkyOnly: _darkSkyOnly,
              onChanged: (value) {
                if (value == _darkSkyOnly) return;
                HapticFeedback.selectionClick();
                setState(() => _darkSkyOnly = value);
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          decoration: BoxDecoration(
            color: AstroTrackColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
          ),
          child: Column(
            children: [
              _TimeAxisHeader(schedule: schedule),
              const SizedBox(height: 8),
              const Divider(
                height: 1,
                thickness: 0.6,
                color: AstroTrackColors.hairline,
              ),
              for (var i = 0; i < sorted.length; i++) ...[
                if (i > 0)
                  const Divider(
                    height: 1,
                    thickness: 0.6,
                    color: AstroTrackColors.hairline,
                  ),
                _PlanetWindowRow(
                  window: sorted[i],
                  schedule: schedule,
                  darkSkyOnly: _darkSkyOnly,
                  onTap: widget.onSelectPlanet == null
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          widget.onSelectPlanet!(sorted[i].planetId);
                        },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CompactToggle extends StatelessWidget {
  final bool darkSkyOnly;
  final ValueChanged<bool> onChanged;

  const _CompactToggle({required this.darkSkyOnly, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: AstroTrackColors.surface,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill('Dark sky', darkSkyOnly, () => onChanged(true)),
          _pill('Rise–Set', !darkSkyOnly, () => onChanged(false)),
        ],
      ),
    );
  }

  Widget _pill(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AstroTrackColors.accentStrong : Colors.transparent,
          borderRadius: BorderRadius.circular(6.5),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? AstroTrackColors.textPrimary
                : AstroTrackColors.textMuted,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _TimeAxisHeader extends StatelessWidget {
  final PlanetVisibilitySchedule schedule;

  const _TimeAxisHeader({required this.schedule});

  @override
  Widget build(BuildContext context) {
    final start = schedule.windowStartUtc;
    final totalMinutes = schedule.windowDuration.inMinutes;
    final labels = [
      'Now',
      _formatHour(start.add(Duration(minutes: (totalMinutes * 0.25).round()))),
      _formatHour(start.add(Duration(minutes: (totalMinutes * 0.50).round()))),
      _formatHour(start.add(Duration(minutes: (totalMinutes * 0.75).round()))),
      _formatHour(start.add(schedule.windowDuration)),
    ];

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < labels.length; i++)
          Text(
            labels[i],
            style: TextStyle(
              color: i == 0
                  ? AstroTrackColors.accent
                  : AstroTrackColors.textMuted,
              fontSize: 10,
              fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w500,
              fontFeatures: AstroTrackType.tabular,
            ),
          ),
      ],
    );
  }
}

class _PlanetWindowRow extends StatelessWidget {
  final PlanetVisibilityWindow window;
  final PlanetVisibilitySchedule schedule;
  final bool darkSkyOnly;
  final VoidCallback? onTap;

  const _PlanetWindowRow({
    required this.window,
    required this.schedule,
    required this.darkSkyOnly,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final intervals = window.intervalsFor(darkSkyOnly: darkSkyOnly);
    final status = PlanetVisibilityStatus.describe(
      context,
      window,
      schedule.windowStartUtc,
      darkSkyOnly: darkSkyOnly,
    );
    final barColor = darkSkyOnly
        ? AstroTrackColors.accent
        : const Color(0xFFB8C7DA);
    final subLabel = window.peakAltitude >= 0
        ? 'Best around ${_formatTime(context, window.peakTimeUtc)}'
        : 'Stays below the horizon';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PlanetThumbnail(planetType: window.type, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            window.name,
                            style: const TextStyle(
                              color: AstroTrackColors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (status.isVisibleNow) ...[
                            const SizedBox(width: 6),
                            Container(
                              width: 5.5,
                              height: 5.5,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AstroTrackColors.live,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subLabel,
                        style: const TextStyle(
                          color: AstroTrackColors.textMuted,
                          fontSize: 10.5,
                          fontFeatures: AstroTrackType.tabular,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      status.timingLine,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: intervals.isEmpty
                            ? AstroTrackColors.textMuted
                            : (status.isVisibleNow
                                  ? AstroTrackColors.live
                                  : (status.isAboveHorizonNow
                                        ? AstroTrackColors.amber
                                        : AstroTrackColors.textPrimary)),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AstroTrackType.tabular,
                      ),
                    ),
                    if (status.remainingText != null)
                      Text(
                        status.remainingText!,
                        style: const TextStyle(
                          color: AstroTrackColors.textMuted,
                          fontSize: 10,
                          fontFeatures: AstroTrackType.tabular,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 7),
            TweenAnimationBuilder<double>(
              key: ValueKey('${window.planetId}_$darkSkyOnly'),
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeOutCubic,
              builder: (context, progress, _) => _VisibilityBar(
                schedule: schedule,
                intervals: intervals,
                peakTimeUtc:
                    window.peakAltitude >= 0 ? window.peakTimeUtc : null,
                barColor: barColor,
                revealProgress: progress,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VisibilityBar extends StatelessWidget {
  final PlanetVisibilitySchedule schedule;
  final List<VisibilityInterval> intervals;
  final DateTime? peakTimeUtc;
  final Color barColor;
  final double revealProgress;

  const _VisibilityBar({
    required this.schedule,
    required this.intervals,
    required this.peakTimeUtc,
    required this.barColor,
    this.revealProgress = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 8,
      width: double.infinity,
      child: CustomPaint(
        painter: _VisibilityBarPainter(
          schedule: schedule,
          intervals: intervals,
          peakTimeUtc: peakTimeUtc,
          barColor: barColor,
          revealProgress: revealProgress,
        ),
      ),
    );
  }
}

class _VisibilityBarPainter extends CustomPainter {
  final PlanetVisibilitySchedule schedule;
  final List<VisibilityInterval> intervals;
  final DateTime? peakTimeUtc;
  final Color barColor;
  final double revealProgress;

  const _VisibilityBarPainter({
    required this.schedule,
    required this.intervals,
    required this.peakTimeUtc,
    required this.barColor,
    this.revealProgress = 1.0,
  });

  double _fraction(DateTime utc) {
    final totalMs = schedule.windowDuration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    final offsetMs = utc.difference(schedule.windowStartUtc).inMilliseconds;
    return (offsetMs / totalMs).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 1.5, size.width, size.height - 3),
      const Radius.circular(3),
    );
    canvas.drawRRect(trackRect, Paint()..color = const Color(0xFF1A1F28));

    canvas.save();
    canvas.clipRRect(trackRect);

    final nightPaint = Paint()..color = const Color(0xFF232B38);
    for (final night in schedule.nightIntervals) {
      final left = _fraction(night.startUtc) * size.width;
      final right = _fraction(night.endUtc) * size.width;
      if (right > left) {
        canvas.drawRect(Rect.fromLTRB(left, 0, right, size.height), nightPaint);
      }
    }

    canvas.clipRect(
      Rect.fromLTWH(0, 0, size.width * revealProgress, size.height),
    );

    final activePaint = Paint()..color = barColor;
    for (final span in intervals) {
      final left = _fraction(span.startUtc) * size.width;
      final right = _fraction(span.endUtc) * size.width;
      if (right > left) {
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTRB(
            left,
            1.5,
            right.clamp(left + 4.0, size.width),
            size.height - 1.5,
          ),
          const Radius.circular(3),
        );
        canvas.drawRRect(rect, activePaint);
      }
    }

    canvas.restore();

    final peak = peakTimeUtc;
    if (peak != null && revealProgress > 0.7) {
      final px = _fraction(peak) * size.width;
      final dotAlpha = ((revealProgress - 0.7) / 0.3).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(px, size.height / 2),
        3.2,
        Paint()..color = AstroTrackColors.background.withValues(alpha: dotAlpha),
      );
      canvas.drawCircle(
        Offset(px, size.height / 2),
        2.2,
        Paint()..color = AstroTrackColors.amber.withValues(alpha: dotAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VisibilityBarPainter oldDelegate) =>
      oldDelegate.schedule != schedule ||
      oldDelegate.intervals != intervals ||
      oldDelegate.peakTimeUtc != peakTimeUtc ||
      oldDelegate.barColor != barColor ||
      oldDelegate.revealProgress != revealProgress;
}

/// Prominent live status pill shown on a planet's Details screen directly under
/// its title ("VISIBLE NOW · Visible until 4:12 AM · 6h 18m left").
class PlanetLiveVisibilityBanner extends StatelessWidget {
  final PlanetVisibilityWindow window;
  final PlanetVisibilitySchedule schedule;

  const PlanetLiveVisibilityBanner({
    super.key,
    required this.window,
    required this.schedule,
  });

  @override
  Widget build(BuildContext context) {
    final status = PlanetVisibilityStatus.describe(
      context,
      window,
      schedule.windowStartUtc,
      darkSkyOnly: true,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: status.accentColor.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: status.accentColor.withValues(alpha: 0.35),
          width: 0.75,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LivePulseDot(
            color: status.accentColor,
            size: 6,
            active: status.isVisibleNow,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  status.badgeText,
                  style: TextStyle(
                    color: status.accentColor,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  status.remainingText != null
                      ? '${status.timingLine}  ·  ${status.remainingText}'
                      : status.timingLine,
                  style: const TextStyle(
                    color: AstroTrackColors.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AstroTrackType.tabular,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact 24-hour visibility card for a single planet on the Details screen.
class PlanetVisibilityDetailCard extends StatelessWidget {
  final PlanetVisibilityWindow window;
  final PlanetVisibilitySchedule schedule;

  const PlanetVisibilityDetailCard({
    super.key,
    required this.window,
    required this.schedule,
  });

  @override
  Widget build(BuildContext context) {
    final status = PlanetVisibilityStatus.describe(
      context,
      window,
      schedule.windowStartUtc,
      darkSkyOnly: true,
    );
    final darkText = _formatIntervals(context, window.darkSkyIntervals, true);
    final horizonText = _formatIntervals(
      context,
      window.horizonIntervals,
      false,
    );
    final peakText = window.peakAltitude >= 0
        ? '${window.peakAltitude.toStringAsFixed(0)}° at ${_formatTime(context, window.peakTimeUtc)}'
        : 'Below horizon';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AstroTrackColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AstroTrackColors.hairline, width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'When to see it (next 24h)',
                  style: TextStyle(
                    color: AstroTrackColors.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                status.badgeText,
                style: TextStyle(
                  color: status.accentColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _TimeAxisHeader(schedule: schedule),
          const SizedBox(height: 6),
          _VisibilityBar(
            schedule: schedule,
            intervals: window.darkSkyIntervals,
            peakTimeUtc: window.peakAltitude >= 0 ? window.peakTimeUtc : null,
            barColor: AstroTrackColors.accent,
          ),
          const SizedBox(height: 12),
          _detailRow(
            status.isVisibleNow ? 'Visible until' : 'Next dark sky',
            status.remainingText != null
                ? '${status.timingLine} (${status.remainingText})'
                : status.timingLine,
            status.accentColor,
          ),
          const Divider(
            height: 12,
            thickness: 0.6,
            color: AstroTrackColors.hairline,
          ),
          _detailRow('Dark sky', darkText, AstroTrackColors.accent),
          const Divider(
            height: 12,
            thickness: 0.6,
            color: AstroTrackColors.hairline,
          ),
          _detailRow('Above horizon', horizonText, AstroTrackColors.textPrimary),
          const Divider(
            height: 12,
            thickness: 0.6,
            color: AstroTrackColors.hairline,
          ),
          _detailRow('Best time', peakText, AstroTrackColors.amber),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value, Color valueColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AstroTrackColors.textMuted,
            fontSize: 12.5,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: valueColor,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFeatures: AstroTrackType.tabular,
            ),
          ),
        ),
      ],
    );
  }
}

String _formatSpan(BuildContext context, VisibilityInterval span) {
  final start = span.startsAtWindowEdge
      ? 'Now'
      : _formatTime(context, span.startUtc);
  final end = span.endsAtWindowEdge
      ? '+24h'
      : _formatTime(context, span.endUtc);
  return '$start – $end';
}

String _formatIntervals(
  BuildContext context,
  List<VisibilityInterval> intervals,
  bool darkSkyOnly,
) {
  if (intervals.isEmpty) return darkSkyOnly ? 'Not tonight' : 'Below horizon';
  return _formatSpan(context, intervals.first);
}

String _formatDurationShort(Duration duration) {
  final totalMinutes = duration.inMinutes;
  if (totalMinutes <= 0) return '< 1m';
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) return '${minutes}m';
  if (minutes == 0) return '${hours}h';
  return '${hours}h ${minutes}m';
}

String _formatTime(BuildContext context, DateTime utc) {
  return TimeOfDay.fromDateTime(utc.toLocal()).format(context);
}

String _formatHour(DateTime utc) {
  final local = utc.toLocal();
  final h = local.hour;
  if (h == 0) return '12 AM';
  if (h == 12) return '12 PM';
  return h < 12 ? '$h AM' : '${h - 12} PM';
}
