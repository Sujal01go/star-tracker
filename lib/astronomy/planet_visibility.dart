import '../models/observation_time.dart';
import '../models/observer_location.dart';
import '../models/planet.dart';
import 'astronomy_engine.dart';
import 'coordinate_transform.dart';

/// A continuous time interval [startUtc]..[endUtc] during which a body meets
/// a visibility condition (either above the horizon or above the horizon while
/// the sky is dark).
class VisibilityInterval {
  final DateTime startUtc;
  final DateTime endUtc;
  final bool startsAtWindowEdge;
  final bool endsAtWindowEdge;

  const VisibilityInterval({
    required this.startUtc,
    required this.endUtc,
    this.startsAtWindowEdge = false,
    this.endsAtWindowEdge = false,
  });

  Duration get duration => endUtc.difference(startUtc);

  bool contains(DateTime utc) =>
      !utc.isBefore(startUtc) && !utc.isAfter(endUtc);
}

/// 24-hour visibility forecast for one Solar System body.
class PlanetVisibilityWindow {
  final String planetId;
  final String name;
  final PlanetType type;
  final String symbol;
  final double apparentMagnitude;
  final double currentAltitude;
  final double peakAltitude;
  final DateTime peakTimeUtc;
  final bool isVisibleNowDarkSky;
  final bool isAboveHorizonNow;

  /// Continuous spans where altitude >= 0° (regardless of sunlight).
  final List<VisibilityInterval> horizonIntervals;

  /// Continuous spans where altitude >= 0° AND Sun altitude <= twilightDeg.
  final List<VisibilityInterval> darkSkyIntervals;

  const PlanetVisibilityWindow({
    required this.planetId,
    required this.name,
    required this.type,
    required this.symbol,
    required this.apparentMagnitude,
    required this.currentAltitude,
    required this.peakAltitude,
    required this.peakTimeUtc,
    required this.isVisibleNowDarkSky,
    required this.isAboveHorizonNow,
    required this.horizonIntervals,
    required this.darkSkyIntervals,
  });

  List<VisibilityInterval> intervalsFor({required bool darkSkyOnly}) =>
      darkSkyOnly ? darkSkyIntervals : horizonIntervals;

  Map<String, Object?> toJson() => {
    'planetId': planetId,
    'name': name,
    'typeIndex': type.index,
    'symbol': symbol,
    'apparentMagnitude': apparentMagnitude,
    'currentAltitude': currentAltitude,
    'peakAltitude': peakAltitude,
    'peakTimeMs': peakTimeUtc.millisecondsSinceEpoch,
    'isVisibleNowDarkSky': isVisibleNowDarkSky,
    'isAboveHorizonNow': isAboveHorizonNow,
    'horizonIntervals': [
      for (final i in horizonIntervals)
        {
          'startMs': i.startUtc.millisecondsSinceEpoch,
          'endMs': i.endUtc.millisecondsSinceEpoch,
          'edgeStart': i.startsAtWindowEdge,
          'edgeEnd': i.endsAtWindowEdge,
        },
    ],
    'darkSkyIntervals': [
      for (final i in darkSkyIntervals)
        {
          'startMs': i.startUtc.millisecondsSinceEpoch,
          'endMs': i.endUtc.millisecondsSinceEpoch,
          'edgeStart': i.startsAtWindowEdge,
          'edgeEnd': i.endsAtWindowEdge,
        },
    ],
  };

  factory PlanetVisibilityWindow.fromJson(Map<String, Object?> json) {
    List<VisibilityInterval> parseIntervals(String key) {
      final raw = json[key] as List<Object?>;
      return [
        for (final item in raw)
          () {
            final map = Map<String, Object?>.from(item! as Map);
            return VisibilityInterval(
              startUtc: DateTime.fromMillisecondsSinceEpoch(
                map['startMs']! as int,
                isUtc: true,
              ),
              endUtc: DateTime.fromMillisecondsSinceEpoch(
                map['endMs']! as int,
                isUtc: true,
              ),
              startsAtWindowEdge: map['edgeStart'] == true,
              endsAtWindowEdge: map['edgeEnd'] == true,
            );
          }(),
      ];
    }

    return PlanetVisibilityWindow(
      planetId: json['planetId']! as String,
      name: json['name']! as String,
      type: PlanetType.values[json['typeIndex']! as int],
      symbol: json['symbol']! as String,
      apparentMagnitude: (json['apparentMagnitude']! as num).toDouble(),
      currentAltitude: (json['currentAltitude']! as num).toDouble(),
      peakAltitude: (json['peakAltitude']! as num).toDouble(),
      peakTimeUtc: DateTime.fromMillisecondsSinceEpoch(
        json['peakTimeMs']! as int,
        isUtc: true,
      ),
      isVisibleNowDarkSky: json['isVisibleNowDarkSky'] == true,
      isAboveHorizonNow: json['isAboveHorizonNow'] == true,
      horizonIntervals: parseIntervals('horizonIntervals'),
      darkSkyIntervals: parseIntervals('darkSkyIntervals'),
    );
  }
}

/// Complete 24-hour Solar System visibility schedule, including night bands.
class PlanetVisibilitySchedule {
  final DateTime windowStartUtc;
  final Duration windowDuration;
  final double twilightSunAltitudeDeg;
  final List<VisibilityInterval> nightIntervals;
  final List<PlanetVisibilityWindow> planets;

  const PlanetVisibilitySchedule({
    required this.windowStartUtc,
    required this.windowDuration,
    required this.twilightSunAltitudeDeg,
    required this.nightIntervals,
    required this.planets,
  });

  DateTime get windowEndUtc => windowStartUtc.add(windowDuration);

  Map<String, Object?> toJson() => {
    'windowStartMs': windowStartUtc.millisecondsSinceEpoch,
    'windowMinutes': windowDuration.inMinutes,
    'twilightSunAlt': twilightSunAltitudeDeg,
    'nightIntervals': [
      for (final i in nightIntervals)
        {
          'startMs': i.startUtc.millisecondsSinceEpoch,
          'endMs': i.endUtc.millisecondsSinceEpoch,
          'edgeStart': i.startsAtWindowEdge,
          'edgeEnd': i.endsAtWindowEdge,
        },
    ],
    'planets': [for (final p in planets) p.toJson()],
  };

  factory PlanetVisibilitySchedule.fromJson(Map<String, Object?> json) {
    final rawNight = json['nightIntervals'] as List<Object?>;
    final rawPlanets = json['planets'] as List<Object?>;
    return PlanetVisibilitySchedule(
      windowStartUtc: DateTime.fromMillisecondsSinceEpoch(
        json['windowStartMs']! as int,
        isUtc: true,
      ),
      windowDuration: Duration(minutes: json['windowMinutes']! as int),
      twilightSunAltitudeDeg: (json['twilightSunAlt']! as num).toDouble(),
      nightIntervals: [
        for (final item in rawNight)
          () {
            final map = Map<String, Object?>.from(item! as Map);
            return VisibilityInterval(
              startUtc: DateTime.fromMillisecondsSinceEpoch(
                map['startMs']! as int,
                isUtc: true,
              ),
              endUtc: DateTime.fromMillisecondsSinceEpoch(
                map['endMs']! as int,
                isUtc: true,
              ),
              startsAtWindowEdge: map['edgeStart'] == true,
              endsAtWindowEdge: map['edgeEnd'] == true,
            );
          }(),
      ],
      planets: [
        for (final item in rawPlanets)
          PlanetVisibilityWindow.fromJson(
            Map<String, Object?>.from(item! as Map),
          ),
      ],
    );
  }
}

/// Computes accurate rise/set and dark-sky visibility intervals for Solar System
/// bodies over a rolling window (default 24 hours).
class PlanetVisibilityCalculator {
  /// Civil twilight threshold: Sun below -6° marks a usefully dark sky for
  /// planets and the Moon.
  static const double civilTwilightDeg = -6.0;

  /// Top-level isolate-friendly entry point.
  static Map<String, Object?> computeSerialized(Map<String, Object?> args) {
    final startUtc = DateTime.fromMillisecondsSinceEpoch(
      args['startMs']! as int,
      isUtc: true,
    );
    final location = ObserverLocation(
      latitude: (args['latitude']! as num).toDouble(),
      longitude: (args['longitude']! as num).toDouble(),
      altitudeMeters: (args['altitudeMeters']! as num).toDouble(),
      name: (args['locationName'] as String?) ?? 'Observer',
    );
    final durationMinutes = (args['durationMinutes'] as int?) ?? 24 * 60;
    final sampleMinutes = (args['sampleMinutes'] as int?) ?? 10;
    final applyRefraction = args['applyRefraction'] == true;
    final onlyPlanetId = args['onlyPlanetId'] as String?;

    final schedule = computeSchedule(
      startUtc: startUtc,
      location: location,
      duration: Duration(minutes: durationMinutes),
      sampleStep: Duration(minutes: sampleMinutes),
      applyRefraction: applyRefraction,
      onlyPlanetId: onlyPlanetId,
    );
    return schedule.toJson();
  }

  /// Calculates 24-hour visibility intervals for Moon, Mercury, Venus, Mars,
  /// Jupiter, Saturn, Uranus, Neptune, and Pluto (or any single body in
  /// [AstronomyEngine.solarSystemObjects] when [onlyPlanetId] is provided).
  static PlanetVisibilitySchedule computeSchedule({
    required DateTime startUtc,
    required ObserverLocation location,
    Duration duration = const Duration(hours: 24),
    Duration sampleStep = const Duration(minutes: 10),
    double twilightSunAltitudeDeg = civilTwilightDeg,
    bool applyRefraction = false,
    String? onlyPlanetId,
  }) {
    final baseUtc = startUtc.toUtc();
    final totalMinutes = duration.inMinutes;
    final stepMinutes = sampleStep.inMinutes.clamp(1, 60);
    final steps = (totalMinutes / stepMinutes).ceil();

    final engine = AstronomyEngine(
      location: location,
      time: ObservationTime.manual(baseUtc),
    );
    engine.setRefractionEnabled(applyRefraction);

    try {
      final sourceBodies = onlyPlanetId != null
          ? engine.solarSystemObjects
          : engine.planets;
      final trackedBodies = sourceBodies
          .where(
            (p) =>
                !p.isSun &&
                p.type != PlanetType.earth &&
                (onlyPlanetId == null || p.id == onlyPlanetId),
          )
          .toList(growable: false);

      final sampleTimes = <DateTime>[];
      final sunAltitudes = <double>[];
      final bodyAltitudes = <String, List<double>>{
        for (final body in trackedBodies) body.id: <double>[],
      };

      for (var i = 0; i <= steps; i++) {
        final minutes = (i * stepMinutes).clamp(0, totalMinutes);
        final t = baseUtc.add(Duration(minutes: minutes));
        sampleTimes.add(t);
        engine.updateTime(ObservationTime.manual(t));
        final positions = engine.solarSystemPositions;
        sunAltitudes.add(positions['SUN']?.altitude ?? -90.0);
        for (final body in trackedBodies) {
          bodyAltitudes[body.id]!.add(positions[body.id]?.altitude ?? -90.0);
        }
      }

      // Compute night intervals (Sun <= twilightSunAltitudeDeg) with 1-min refinement.
      final nightIntervals = _extractIntervals(
        times: sampleTimes,
        condition: (i) => sunAltitudes[i] <= twilightSunAltitudeDeg,
        refineCrossing: (a, b) => _refineConditionCrossing(
          a,
          b,
          evaluator: (t) => _sampleBodyAltitude(
            location: location,
            timeUtc: t,
            planetId: 'SUN',
            applyRefraction: applyRefraction,
          ) <= twilightSunAltitudeDeg,
        ),
      );

      final windows = <PlanetVisibilityWindow>[];
      for (final body in trackedBodies) {
        final alts = bodyAltitudes[body.id]!;
        var peakAlt = alts.first;
        var peakIdx = 0;
        for (var i = 1; i < alts.length; i++) {
          if (alts[i] > peakAlt) {
            peakAlt = alts[i];
            peakIdx = i;
          }
        }

        final horizonIntervals = _extractIntervals(
          times: sampleTimes,
          condition: (i) => alts[i] >= 0.0,
          refineCrossing: (a, b) => _refineConditionCrossing(
            a,
            b,
            evaluator: (t) => _sampleBodyAltitude(
              location: location,
              timeUtc: t,
              planetId: body.id,
              applyRefraction: applyRefraction,
            ) >= 0.0,
          ),
        );

        final darkSkyIntervals = _extractIntervals(
          times: sampleTimes,
          condition: (i) =>
              alts[i] >= 0.0 && sunAltitudes[i] <= twilightSunAltitudeDeg,
          refineCrossing: (a, b) => _refineConditionCrossing(
            a,
            b,
            evaluator: (t) {
              final pair = _sampleBodyAndSunAltitude(
                location: location,
                timeUtc: t,
                planetId: body.id,
                applyRefraction: applyRefraction,
              );
              return pair.bodyAlt >= 0.0 &&
                  pair.sunAlt <= twilightSunAltitudeDeg;
            },
          ),
        );

        windows.add(
          PlanetVisibilityWindow(
            planetId: body.id,
            name: body.name,
            type: body.type,
            symbol: body.symbol,
            apparentMagnitude: body.apparentMagnitude,
            currentAltitude: alts.first,
            peakAltitude: peakAlt,
            peakTimeUtc: sampleTimes[peakIdx],
            isVisibleNowDarkSky:
                alts.first >= 0.0 &&
                sunAltitudes.first <= twilightSunAltitudeDeg,
            isAboveHorizonNow: alts.first >= 0.0,
            horizonIntervals: horizonIntervals,
            darkSkyIntervals: darkSkyIntervals,
          ),
        );
      }

      return PlanetVisibilitySchedule(
        windowStartUtc: baseUtc,
        windowDuration: duration,
        twilightSunAltitudeDeg: twilightSunAltitudeDeg,
        nightIntervals: nightIntervals,
        planets: windows,
      );
    } finally {
      engine.dispose();
    }
  }

  static List<VisibilityInterval> _extractIntervals({
    required List<DateTime> times,
    required bool Function(int index) condition,
    required DateTime Function(DateTime a, DateTime b) refineCrossing,
  }) {
    final intervals = <VisibilityInterval>[];
    DateTime? activeStart;
    var activeEdgeStart = false;

    for (var i = 0; i < times.length; i++) {
      final ok = condition(i);
      if (i == 0) {
        if (ok) {
          activeStart = times[0];
          activeEdgeStart = true;
        }
        continue;
      }

      final prevOk = condition(i - 1);
      if (!prevOk && ok) {
        activeStart = refineCrossing(times[i - 1], times[i]);
        activeEdgeStart = false;
      } else if (prevOk && !ok && activeStart != null) {
        final end = refineCrossing(times[i - 1], times[i]);
        intervals.add(
          VisibilityInterval(
            startUtc: activeStart,
            endUtc: end,
            startsAtWindowEdge: activeEdgeStart,
            endsAtWindowEdge: false,
          ),
        );
        activeStart = null;
        activeEdgeStart = false;
      }
    }

    if (activeStart != null) {
      intervals.add(
        VisibilityInterval(
          startUtc: activeStart,
          endUtc: times.last,
          startsAtWindowEdge: activeEdgeStart,
          endsAtWindowEdge: true,
        ),
      );
    }

    return intervals;
  }

  /// Binary-searches a transition between [a] and [b] down to ≤ 1 minute.
  static DateTime _refineConditionCrossing(
    DateTime a,
    DateTime b, {
    required bool Function(DateTime timeUtc) evaluator,
  }) {
    var lo = a;
    var hi = b;
    final loVal = evaluator(lo);
    for (var step = 0; step < 5; step++) {
      if (hi.difference(lo).inSeconds <= 60) break;
      final midMs =
          lo.millisecondsSinceEpoch +
          (hi.millisecondsSinceEpoch - lo.millisecondsSinceEpoch) ~/ 2;
      final mid = DateTime.fromMillisecondsSinceEpoch(midMs, isUtc: true);
      if (evaluator(mid) == loVal) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final avgMs =
        lo.millisecondsSinceEpoch +
        (hi.millisecondsSinceEpoch - lo.millisecondsSinceEpoch) ~/ 2;
    return DateTime.fromMillisecondsSinceEpoch(avgMs, isUtc: true);
  }

  static double _sampleBodyAltitude({
    required ObserverLocation location,
    required DateTime timeUtc,
    required String planetId,
    required bool applyRefraction,
  }) {
    final engine = AstronomyEngine(
      location: location,
      time: ObservationTime.manual(timeUtc),
    );
    engine.setRefractionEnabled(applyRefraction);
    try {
      final planet = engine.getPlanetById(planetId);
      if (planet == null) return -90.0;
      final topocentric = CoordinateTransform.geocentricToTopocentricEquatorial(
        rightAscensionDeg: planet.rightAscension,
        declinationDeg: planet.declination,
        distanceAu: planet.distanceAu,
        latitudeDeg: location.latitude,
        altitudeMeters: location.altitudeMeters,
        lstDeg: engine.currentLst,
      );
      return CoordinateTransform.equatorialToHorizontal(
        raDeg: topocentric.rightAscension,
        decDeg: topocentric.declination,
        latitudeDeg: location.latitude,
        lstDeg: engine.currentLst,
        applyRefraction: applyRefraction,
      ).altitude;
    } finally {
      engine.dispose();
    }
  }

  static ({double bodyAlt, double sunAlt}) _sampleBodyAndSunAltitude({
    required ObserverLocation location,
    required DateTime timeUtc,
    required String planetId,
    required bool applyRefraction,
  }) {
    final engine = AstronomyEngine(
      location: location,
      time: ObservationTime.manual(timeUtc),
    );
    engine.setRefractionEnabled(applyRefraction);
    try {
      final positions = engine.solarSystemPositions;
      return (
        bodyAlt: positions[planetId]?.altitude ?? -90.0,
        sunAlt: positions['SUN']?.altitude ?? -90.0,
      );
    } finally {
      engine.dispose();
    }
  }
}
