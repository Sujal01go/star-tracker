import 'dart:math' as math;

import '../models/planet.dart';
import 'planetary_ephemeris.dart';
import 'spherical_geometry.dart';

enum SkyEventKind {
  moonPhase,
  conjunction,
  opposition,
  elongation,
  meteorShower,
}

/// An upcoming offline astronomical event (lunar phase, conjunction,
/// opposition, greatest elongation, or meteor shower peak).
class SkyEvent {
  final String id;
  final SkyEventKind kind;
  final String title;
  final String subtitle;
  final DateTime eventTimeUtc;
  final String? targetPlanetId;
  final double? targetRaDeg;
  final double? targetDecDeg;
  final bool highlight;

  const SkyEvent({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.eventTimeUtc,
    this.targetPlanetId,
    this.targetRaDeg,
    this.targetDecDeg,
    this.highlight = false,
  });

  Map<String, Object?> toJson() => {
    'id': id,
    'kindIndex': kind.index,
    'title': title,
    'subtitle': subtitle,
    'eventTimeMs': eventTimeUtc.millisecondsSinceEpoch,
    'targetPlanetId': targetPlanetId,
    'targetRaDeg': targetRaDeg,
    'targetDecDeg': targetDecDeg,
    'highlight': highlight,
  };

  factory SkyEvent.fromJson(Map<String, Object?> json) => SkyEvent(
    id: json['id']! as String,
    kind: SkyEventKind.values[json['kindIndex']! as int],
    title: json['title']! as String,
    subtitle: json['subtitle']! as String,
    eventTimeUtc: DateTime.fromMillisecondsSinceEpoch(
      json['eventTimeMs']! as int,
      isUtc: true,
    ),
    targetPlanetId: json['targetPlanetId'] as String?,
    targetRaDeg: (json['targetRaDeg'] as num?)?.toDouble(),
    targetDecDeg: (json['targetDecDeg'] as num?)?.toDouble(),
    highlight: json['highlight'] == true,
  );
}

class _MeteorPeakDef {
  final String id;
  final String name;
  final int month;
  final int day;
  final int zhr;
  final double ra;
  final double dec;
  final String bestTime;

  const _MeteorPeakDef({
    required this.id,
    required this.name,
    required this.month,
    required this.day,
    required this.zhr,
    required this.ra,
    required this.dec,
    required this.bestTime,
  });
}

/// Computes upcoming offline astronomical events from the bundled analytical
/// ephemeris and annual IMO meteor shower calendar.
class SkyEventsCalculator {
  static const List<_MeteorPeakDef> _meteorPeaks = [
    _MeteorPeakDef(
      id: 'quadrantids',
      name: 'Quadrantids',
      month: 1,
      day: 3,
      zhr: 110,
      ra: 230.0,
      dec: 49.0,
      bestTime: 'Pre-dawn peak',
    ),
    _MeteorPeakDef(
      id: 'lyrids',
      name: 'Lyrids',
      month: 4,
      day: 22,
      zhr: 18,
      ra: 271.0,
      dec: 34.0,
      bestTime: 'After midnight',
    ),
    _MeteorPeakDef(
      id: 'eta_aquariids',
      name: 'Eta Aquariids',
      month: 5,
      day: 6,
      zhr: 50,
      ra: 338.0,
      dec: -1.0,
      bestTime: 'Before dawn',
    ),
    _MeteorPeakDef(
      id: 'perseids',
      name: 'Perseids',
      month: 8,
      day: 12,
      zhr: 100,
      ra: 48.0,
      dec: 58.0,
      bestTime: 'Late night to dawn',
    ),
    _MeteorPeakDef(
      id: 'orionids',
      name: 'Orionids',
      month: 10,
      day: 21,
      zhr: 20,
      ra: 95.0,
      dec: 16.0,
      bestTime: 'After midnight',
    ),
    _MeteorPeakDef(
      id: 'leonids',
      name: 'Leonids',
      month: 11,
      day: 17,
      zhr: 15,
      ra: 152.0,
      dec: 22.0,
      bestTime: 'Pre-dawn peak',
    ),
    _MeteorPeakDef(
      id: 'geminids',
      name: 'Geminids',
      month: 12,
      day: 14,
      zhr: 120,
      ra: 112.0,
      dec: 33.0,
      bestTime: 'All night peak',
    ),
  ];

  static const Set<String> _brightPlanetIds = {
    'MER',
    'VEN',
    'MAR',
    'JUP',
    'SAT',
  };

  static const Set<String> _outerPlanetIds = {
    'MAR',
    'JUP',
    'SAT',
    'URA',
    'NEP',
  };

  static const Set<String> _innerPlanetIds = {'MER', 'VEN'};

  /// Isolate entrypoint returning JSON-serializable event maps.
  static List<Map<String, Object?>> computeSerialized(
    Map<String, Object?> args,
  ) {
    final startUtc = DateTime.fromMillisecondsSinceEpoch(
      args['startMs']! as int,
      isUtc: true,
    );
    final horizonDays = (args['horizonDays'] as num?)?.toInt() ?? 60;
    return computeEvents(
      startUtc: startUtc,
      horizonDays: horizonDays,
    ).map((e) => e.toJson()).toList(growable: false);
  }

  /// Computes upcoming sky events sorted chronologically.
  static List<SkyEvent> computeEvents({
    required DateTime startUtc,
    int horizonDays = 60,
  }) {
    final start = startUtc.toUtc();
    final events = <SkyEvent>[
      ..._computeMoonPhases(start, horizonDays),
      ..._computePlanetaryEvents(start, math.max(horizonDays, 75)),
      ..._computeMeteorPeaks(start, math.max(horizonDays, 90)),
    ];
    events.sort((a, b) => a.eventTimeUtc.compareTo(b.eventTimeUtc));
    return events;
  }

  static List<SkyEvent> _computeMoonPhases(DateTime start, int horizonDays) {
    const targets = <(double, String, String, bool)>[
      (0.0, 'New Moon', 'Darkest skies for deep-sky observing', true),
      (90.0, 'First Quarter', 'Crisp crater shadows along the terminator', false),
      (180.0, 'Full Moon', 'Bright moonlit sky all night', true),
      (270.0, 'Last Quarter', 'Rises near midnight; dark evening sky', false),
    ];

    double phaseOffset(DateTime t, double targetDeg) {
      final sun = PlanetaryEphemeris.computeSun(t);
      final moon = PlanetaryEphemeris.computeMoon(t);
      final elong = SphericalGeometry.normalizeDegrees360(
        moon.eclipticLongitude - sun.eclipticLongitude,
      );
      return SphericalGeometry.normalizeDegrees180(elong - targetDeg);
    }

    final events = <SkyEvent>[];
    final steps = horizonDays * 4; // 6-hour step
    DateTime prevT = start;
    for (final (deg, label, desc, hi) in targets) {
      var prevVal = phaseOffset(prevT, deg);
      var t = prevT;
      for (var i = 1; i <= steps; i++) {
        final nextT = start.add(Duration(hours: i * 6));
        final nextVal = phaseOffset(nextT, deg);
        // Detect positive-going crossing through 0° without wrap discontinuity.
        if (prevVal < 0 && nextVal >= 0 && (nextVal - prevVal) < 90.0) {
          final refined = _refineZeroCrossing(
            t,
            nextT,
            (dt) => phaseOffset(dt, deg),
          );
          events.add(
            SkyEvent(
              id: 'moon_${deg.toInt()}_${refined.millisecondsSinceEpoch}',
              kind: SkyEventKind.moonPhase,
              title: label,
              subtitle: desc,
              eventTimeUtc: refined,
              targetPlanetId: 'MOON',
              highlight: hi,
            ),
          );
        }
        prevVal = nextVal;
        t = nextT;
      }
    }
    return events;
  }

  static List<SkyEvent> _computePlanetaryEvents(
    DateTime start,
    int horizonDays,
  ) {
    final events = <SkyEvent>[];
    final steps = horizonDays * 2; // 12-hour step
    final snapshots = <({DateTime time, Map<String, Planet> bodies})>[];
    for (var i = 0; i <= steps; i++) {
      final t = start.add(Duration(hours: i * 12));
      final all = PlanetaryEphemeris.computeAllPlanets(t);
      snapshots.add((
        time: t,
        bodies: {for (final b in all) b.id: b},
      ));
    }

    // 1. Conjunctions (Moon + bright planet OR two bright planets <= 6°)
    final pairList = <(String, String)>[];
    final brightIds = _brightPlanetIds.toList();
    for (final pid in brightIds) {
      pairList.add(('MOON', pid));
    }
    for (var i = 0; i < brightIds.length; i++) {
      for (var j = i + 1; j < brightIds.length; j++) {
        pairList.add((brightIds[i], brightIds[j]));
      }
    }

    double pairSep(DateTime t, String aId, String bId) {
      final bodies = {
        for (final b in PlanetaryEphemeris.computeAllPlanets(t)) b.id: b,
      };
      final a = bodies[aId];
      final b = bodies[bId];
      if (a == null || b == null) return 180.0;
      return _angularSepDeg(a, b);
    }

    for (final (aId, bId) in pairList) {
      for (var i = 1; i < snapshots.length - 1; i++) {
        final aPrev = snapshots[i - 1].bodies[aId];
        final bPrev = snapshots[i - 1].bodies[bId];
        final aCurr = snapshots[i].bodies[aId];
        final bCurr = snapshots[i].bodies[bId];
        final aNext = snapshots[i + 1].bodies[aId];
        final bNext = snapshots[i + 1].bodies[bId];
        if (aPrev == null ||
            bPrev == null ||
            aCurr == null ||
            bCurr == null ||
            aNext == null ||
            bNext == null) {
          continue;
        }
        final dPrev = _angularSepDeg(aPrev, bPrev);
        final dCurr = _angularSepDeg(aCurr, bCurr);
        final dNext = _angularSepDeg(aNext, bNext);
        if (dCurr <= 6.0 && dCurr <= dPrev && dCurr < dNext) {
          final minTime = _refineLocalMin(
            snapshots[i - 1].time,
            snapshots[i + 1].time,
            (t) => pairSep(t, aId, bId),
          );
          final minSep = pairSep(minTime, aId, bId);
          if (minSep <= 6.0) {
            final focusId = aId == 'MOON' ? bId : aId;
            events.add(
              SkyEvent(
                id: 'conj_${aId}_${bId}_${minTime.millisecondsSinceEpoch}',
                kind: SkyEventKind.conjunction,
                title: '${aCurr.name} & ${bCurr.name}',
                subtitle:
                    'Close pass · ${minSep.toStringAsFixed(1)}° apart in the sky',
                eventTimeUtc: minTime,
                targetPlanetId: focusId,
                highlight: minSep <= 2.5,
              ),
            );
          }
        }
      }
    }

    // 2. Oppositions (outer planets crossing 180° solar elongation)
    for (final pid in _outerPlanetIds) {
      double oppOffset(DateTime t) {
        final bodies = {
          for (final b in PlanetaryEphemeris.computeAllPlanets(t)) b.id: b,
        };
        final sun = bodies['SUN'];
        final p = bodies[pid];
        if (sun == null || p == null) return 0.0;
        final elong = SphericalGeometry.normalizeDegrees360(
          p.eclipticLongitude - sun.eclipticLongitude,
        );
        return SphericalGeometry.normalizeDegrees180(elong - 180.0);
      }

      for (var i = 1; i < snapshots.length; i++) {
        final sunP = snapshots[i - 1].bodies['SUN'];
        final pPrev = snapshots[i - 1].bodies[pid];
        final sunC = snapshots[i].bodies['SUN'];
        final pCurr = snapshots[i].bodies[pid];
        if (sunP == null || pPrev == null || sunC == null || pCurr == null) {
          continue;
        }
        final vPrev = SphericalGeometry.normalizeDegrees180(
          SphericalGeometry.normalizeDegrees360(
                pPrev.eclipticLongitude - sunP.eclipticLongitude,
              ) -
              180.0,
        );
        final vCurr = SphericalGeometry.normalizeDegrees180(
          SphericalGeometry.normalizeDegrees360(
                pCurr.eclipticLongitude - sunC.eclipticLongitude,
              ) -
              180.0,
        );
        if (vPrev > 0 && vCurr <= 0 && (vPrev - vCurr) < 40.0) {
          final refined = _refineZeroCrossing(
            snapshots[i - 1].time,
            snapshots[i].time,
            oppOffset,
          );
          events.add(
            SkyEvent(
              id: 'opp_${pid}_${refined.millisecondsSinceEpoch}',
              kind: SkyEventKind.opposition,
              title: '${pCurr.name} at opposition',
              subtitle: 'Closest & brightest night of the year',
              eventTimeUtc: refined,
              targetPlanetId: pid,
              highlight: true,
            ),
          );
        }
      }
    }

    // 3. Greatest Elongations (Mercury & Venus)
    for (final pid in _innerPlanetIds) {
      final minDeg = pid == 'MER' ? 15.0 : 35.0;
      for (var i = 1; i < snapshots.length - 1; i++) {
        final s0 = snapshots[i - 1].bodies['SUN'];
        final p0 = snapshots[i - 1].bodies[pid];
        final s1 = snapshots[i].bodies['SUN'];
        final p1 = snapshots[i].bodies[pid];
        final s2 = snapshots[i + 1].bodies['SUN'];
        final p2 = snapshots[i + 1].bodies[pid];
        if (s0 == null ||
            p0 == null ||
            s1 == null ||
            p1 == null ||
            s2 == null ||
            p2 == null) {
          continue;
        }
        final sep0 = _angularSepDeg(p0, s0);
        final sep1 = _angularSepDeg(p1, s1);
        final sep2 = _angularSepDeg(p2, s2);
        if (sep1 >= minDeg && sep1 >= sep0 && sep1 > sep2) {
          final signed = SphericalGeometry.normalizeDegrees180(
            p1.eclipticLongitude - s1.eclipticLongitude,
          );
          final isEvening = signed > 0;
          events.add(
            SkyEvent(
              id: 'elong_${pid}_${snapshots[i].time.millisecondsSinceEpoch}',
              kind: SkyEventKind.elongation,
              title: '${p1.name} greatest elongation',
              subtitle:
                  '${sep1.toStringAsFixed(0)}° ${isEvening ? 'east · Best evening view' : 'west · Best dawn view'}',
              eventTimeUtc: snapshots[i].time,
              targetPlanetId: pid,
              highlight: pid == 'VEN' || sep1 >= 22.0,
            ),
          );
        }
      }
    }

    return events;
  }

  static List<SkyEvent> _computeMeteorPeaks(DateTime start, int horizonDays) {
    final end = start.add(Duration(days: horizonDays));
    final events = <SkyEvent>[];
    for (final year in {start.year, end.year}) {
      for (final def in _meteorPeaks) {
        final peak = DateTime.utc(year, def.month, def.day, 21, 0);
        if (!peak.isBefore(start.subtract(const Duration(hours: 12))) &&
            !peak.isAfter(end)) {
          events.add(
            SkyEvent(
              id: 'meteor_${def.id}_$year',
              kind: SkyEventKind.meteorShower,
              title: '${def.name} peak',
              subtitle: 'Up to ~${def.zhr}/hr · ${def.bestTime}',
              eventTimeUtc: peak,
              targetRaDeg: def.ra,
              targetDecDeg: def.dec,
              highlight: def.zhr >= 50,
            ),
          );
        }
      }
    }
    return events;
  }

  static double _angularSepDeg(Planet a, Planet b) {
    final ra1 = SphericalGeometry.toRadians(a.rightAscension);
    final dec1 = SphericalGeometry.toRadians(a.declination);
    final ra2 = SphericalGeometry.toRadians(b.rightAscension);
    final dec2 = SphericalGeometry.toRadians(b.declination);
    final dRa = ra2 - ra1;
    final sinDDec = math.sin((dec2 - dec1) / 2.0);
    final sinDRa = math.sin(dRa / 2.0);
    final h =
        sinDDec * sinDDec + math.cos(dec1) * math.cos(dec2) * sinDRa * sinDRa;
    return 2.0 *
        math.asin(math.sqrt(h.clamp(0.0, 1.0))) *
        (180.0 / math.pi);
  }

  static DateTime _refineZeroCrossing(
    DateTime a,
    DateTime b,
    double Function(DateTime t) fn,
  ) {
    var lo = a;
    var hi = b;
    final loPos = fn(lo) >= 0;
    for (var i = 0; i < 8; i++) {
      final midMs =
          lo.millisecondsSinceEpoch +
          ((hi.millisecondsSinceEpoch - lo.millisecondsSinceEpoch) ~/ 2);
      final mid = DateTime.fromMillisecondsSinceEpoch(midMs, isUtc: true);
      if ((fn(mid) >= 0) == loPos) {
        lo = mid;
      } else {
        hi = mid;
      }
      if (hi.difference(lo).inMinutes <= 5) break;
    }
    return DateTime.fromMillisecondsSinceEpoch(
      (lo.millisecondsSinceEpoch + hi.millisecondsSinceEpoch) ~/ 2,
      isUtc: true,
    );
  }

  static DateTime _refineLocalMin(
    DateTime a,
    DateTime b,
    double Function(DateTime t) fn,
  ) {
    var loMs = a.millisecondsSinceEpoch.toDouble();
    var hiMs = b.millisecondsSinceEpoch.toDouble();
    for (var i = 0; i < 8; i++) {
      final m1 = loMs + (hiMs - loMs) / 3.0;
      final m2 = hiMs - (hiMs - loMs) / 3.0;
      final v1 = fn(DateTime.fromMillisecondsSinceEpoch(m1.round(), isUtc: true));
      final v2 = fn(DateTime.fromMillisecondsSinceEpoch(m2.round(), isUtc: true));
      if (v1 < v2) {
        hiMs = m2;
      } else {
        loMs = m1;
      }
      if (hiMs - loMs <= 30 * 60 * 1000) break;
    }
    return DateTime.fromMillisecondsSinceEpoch(
      ((loMs + hiMs) / 2.0).round(),
      isUtc: true,
    );
  }
}
