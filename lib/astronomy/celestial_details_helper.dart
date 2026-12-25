import 'dart:math' as math;

import '../models/constellation.dart';
import '../models/deep_sky_object.dart';
import '../models/planet.dart';
import '../models/star.dart';
import 'astronomical_time.dart';
import 'astronomy_engine.dart';
import 'coordinate_transform.dart';
import 'planet_visibility.dart';
import 'planetary_ephemeris.dart';
import 'sidereal_time.dart';

/// Rich astrophysical metadata and observing guidance synthesized offline
/// for any star, nebula, galaxy, cluster, or constellation.
class CelestialObservingDetails {
  final String equipmentLabel;
  final String skyCondition;
  final String bestSeason;
  final String typeSummary;
  final String observingTip;
  final int? estimatedTempKelvin;
  final String? spectralSummary;
  final double? absoluteMagnitude;
  final double? properMotionTotalMasYr;

  const CelestialObservingDetails({
    required this.equipmentLabel,
    required this.skyCondition,
    required this.bestSeason,
    required this.typeSummary,
    required this.observingTip,
    this.estimatedTempKelvin,
    this.spectralSummary,
    this.absoluteMagnitude,
    this.properMotionTotalMasYr,
  });
}

/// Computes exact 24-hour visibility schedules for fixed-sky RA/Dec objects
/// (stars, star-hopping stars, nebulae, galaxies, clusters, constellations)
/// reusing [PlanetVisibilitySchedule] and [PlanetVisibilityWindow] so the UI
/// stays completely unified with Solar System visibility timelines.
class FixedTargetVisibilityCalculator {
  static const double defaultTwilightSunAltDeg = -6.0;

  /// Computes a 24-hour visibility schedule for any fixed equatorial target
  /// synchronously (takes < 0.5 ms for a single RA/Dec coordinate).
  static PlanetVisibilitySchedule computeSchedule({
    required String id,
    required String name,
    required double rightAscensionDeg,
    required double declinationDeg,
    required double apparentMagnitude,
    required AstronomyEngine engine,
    String symbol = '✦',
    PlanetType displayType = PlanetType.pluto,
    Duration duration = const Duration(hours: 24),
    int sampleMinutes = 10,
    double twilightSunAltitudeDeg = defaultTwilightSunAltDeg,
  }) {
    final startUtc = engine.time.utcDateTime;
    final lat = engine.location.latitude;
    final lon = engine.location.longitude;
    final applyRefraction = engine.applyRefraction;
    final totalMinutes = duration.inMinutes;

    // Sample the Sun every 2 hours (13 samples) and linearly interpolate for
    // accurate twilight crossings without allocating a full AstronomyEngine.
    const sunStepMin = 120;
    final sunSampleCount = (totalMinutes / sunStepMin).ceil();
    final sunSamples = <double>[];
    for (var i = 0; i <= sunSampleCount; i++) {
      final offsetMin = math.min(i * sunStepMin, totalMinutes);
      final t = startUtc.add(Duration(minutes: offsetMin));
      final sun = PlanetaryEphemeris.computeSun(t);
      final jd = AstronomicalTime.julianDate(t);
      final gast = SiderealTime.greenwichApparentSiderealTime(jd);
      final lst = SiderealTime.localSiderealTime(gast, lon);
      sunSamples.add(
        CoordinateTransform.equatorialToHorizontal(
          raDeg: sun.rightAscension,
          decDeg: sun.declination,
          latitudeDeg: lat,
          lstDeg: lst,
          applyRefraction: applyRefraction,
        ).altitude,
      );
    }

    double evalSunAlt(DateTime t) {
      final mins = (t.difference(startUtc).inSeconds / 60.0).clamp(
        0.0,
        totalMinutes.toDouble(),
      );
      final idxF = mins / sunStepMin;
      final lo = idxF.floor().clamp(0, sunSamples.length - 1);
      final hi = math.min(lo + 1, sunSamples.length - 1);
      return sunSamples[lo] + (sunSamples[hi] - sunSamples[lo]) * (idxF - lo);
    }

    double evalTargetAlt(DateTime t) {
      final jd = AstronomicalTime.julianDate(t);
      final gast = SiderealTime.greenwichApparentSiderealTime(jd);
      final lst = SiderealTime.localSiderealTime(gast, lon);
      return CoordinateTransform.equatorialToHorizontal(
        raDeg: rightAscensionDeg,
        decDeg: declinationDeg,
        latitudeDeg: lat,
        lstDeg: lst,
        applyRefraction: applyRefraction,
      ).altitude;
    }

    final stepCount = (totalMinutes / sampleMinutes).ceil();
    final sampleTimes = <DateTime>[];
    final targetAlts = <double>[];
    final sunAlts = <double>[];

    double peakAlt = -90.0;
    DateTime peakTime = startUtc;

    for (var i = 0; i <= stepCount; i++) {
      final offsetMin = math.min(i * sampleMinutes, totalMinutes);
      final t = startUtc.add(Duration(minutes: offsetMin));
      final targetAlt = evalTargetAlt(t);
      final sunAlt = evalSunAlt(t);

      sampleTimes.add(t);
      targetAlts.add(targetAlt);
      sunAlts.add(sunAlt);

      if (targetAlt > peakAlt) {
        peakAlt = targetAlt;
        peakTime = t;
      }
    }

    final horizonIntervals = _extractIntervals(
      sampleTimes,
      [for (final alt in targetAlts) alt >= 0.0],
      (t) => evalTargetAlt(t),
    );
    final nightIntervals = _extractIntervals(
      sampleTimes,
      [for (final sun in sunAlts) sun <= twilightSunAltitudeDeg],
      (t) => twilightSunAltitudeDeg - evalSunAlt(t),
    );
    final darkSkyIntervals = _extractIntervals(
      sampleTimes,
      [
        for (var i = 0; i < sampleTimes.length; i++)
          targetAlts[i] >= 0.0 && sunAlts[i] <= twilightSunAltitudeDeg,
      ],
      (t) => math.min(
        evalTargetAlt(t),
        twilightSunAltitudeDeg - evalSunAlt(t),
      ),
    );

    final currentAlt = targetAlts.first;
    final currentSunAlt = sunAlts.first;

    return PlanetVisibilitySchedule(
      windowStartUtc: startUtc,
      windowDuration: duration,
      twilightSunAltitudeDeg: twilightSunAltitudeDeg,
      nightIntervals: nightIntervals,
      planets: [
        PlanetVisibilityWindow(
          planetId: id,
          name: name,
          type: displayType,
          symbol: symbol,
          apparentMagnitude: apparentMagnitude,
          currentAltitude: currentAlt,
          peakAltitude: peakAlt,
          peakTimeUtc: peakTime,
          isVisibleNowDarkSky:
              currentAlt >= 0.0 && currentSunAlt <= twilightSunAltitudeDeg,
          isAboveHorizonNow: currentAlt >= 0.0,
          horizonIntervals: horizonIntervals,
          darkSkyIntervals: darkSkyIntervals,
        ),
      ],
    );
  }

  static List<VisibilityInterval> _extractIntervals(
    List<DateTime> times,
    List<bool> states,
    double Function(DateTime utc) signedValue,
  ) {
    if (times.isEmpty) return const [];
    final intervals = <VisibilityInterval>[];
    var inSpan = states.first;
    DateTime? spanStart = inSpan ? times.first : null;
    var startsAtEdge = inSpan;

    for (var i = 1; i < times.length; i++) {
      if (states[i] == inSpan) continue;
      final crossing = _refineCrossing(times[i - 1], times[i], signedValue);
      if (!inSpan) {
        spanStart = crossing;
        startsAtEdge = false;
        inSpan = true;
      } else {
        if (spanStart != null && crossing.isAfter(spanStart)) {
          intervals.add(
            VisibilityInterval(
              startUtc: spanStart,
              endUtc: crossing,
              startsAtWindowEdge: startsAtEdge,
              endsAtWindowEdge: false,
            ),
          );
        }
        spanStart = null;
        inSpan = false;
      }
    }

    if (inSpan && spanStart != null && times.last.isAfter(spanStart)) {
      intervals.add(
        VisibilityInterval(
          startUtc: spanStart,
          endUtc: times.last,
          startsAtWindowEdge: startsAtEdge,
          endsAtWindowEdge: true,
        ),
      );
    }
    return intervals;
  }

  static DateTime _refineCrossing(
    DateTime a,
    DateTime b,
    double Function(DateTime utc) signedValue,
  ) {
    var lo = a;
    var hi = b;
    final valLo = signedValue(lo);
    final loPos = valLo >= 0.0;
    for (var step = 0; step < 6; step++) {
      final midMs =
          lo.millisecondsSinceEpoch +
          ((hi.millisecondsSinceEpoch - lo.millisecondsSinceEpoch) ~/ 2);
      final mid = DateTime.fromMillisecondsSinceEpoch(midMs, isUtc: true);
      if ((signedValue(mid) >= 0.0) == loPos) {
        lo = mid;
      } else {
        hi = mid;
      }
      if (hi.difference(lo).inSeconds <= 30) break;
    }
    return DateTime.fromMillisecondsSinceEpoch(
      (lo.millisecondsSinceEpoch + hi.millisecondsSinceEpoch) ~/ 2,
      isUtc: true,
    );
  }
}

/// Synthesizes accurate astrophysical details and practical observing guidance
/// for any Star, DeepSkyObject (nebula/galaxy/cluster), or Constellation.
class CelestialDetailsHelper {
  static const List<String> _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  /// Approximate best evening observing month(s) when [raDeg] transits high
  /// around 9–11 PM local time.
  static String bestSeasonForRa(double raDeg) {
    // At ~21:30–22:00 local time on Sep 22 (RA 0h = Sun 12h + 10h ≈ 22h -> Oct 22 = 0h).
    // Roughly: month index (0=Jan) shifts by RA/30° from November (RA=0°).
    final norm = ((raDeg % 360.0) + 360.0) % 360.0;
    final idx = ((norm / 30.0) + 10.0).round() % 12;
    final nextIdx = (idx + 1) % 12;
    return '${_months[idx]} – ${_months[nextIdx]}';
  }

  /// Estimates surface temperature (Kelvin) from B-V color index via
  /// Ballesteros's formula.
  static int? estimateTemperatureKelvin(double? bv) {
    if (bv == null) return null;
    final clamped = bv.clamp(-0.4, 2.2);
    final t =
        4600.0 *
        (1.0 / (0.92 * clamped + 1.7) + 1.0 / (0.92 * clamped + 0.62));
    return (t / 50.0).round() * 50;
  }

  static String? spectralDescription(Star star) {
    final spec = (star.spectralType ?? '').trim().toUpperCase();
    final bv = star.colorIndexBv;
    final letter = spec.isNotEmpty
        ? spec[0]
        : (bv == null
              ? ''
              : (bv < -0.15
                    ? 'O'
                    : bv < 0.0
                    ? 'B'
                    : bv < 0.3
                    ? 'A'
                    : bv < 0.58
                    ? 'F'
                    : bv < 0.82
                    ? 'G'
                    : bv < 1.38
                    ? 'K'
                    : 'M'));
    return switch (letter) {
      'O' => 'O-type blue superhot star (>30,000 K class)',
      'B' => 'B-type luminous blue-white star',
      'A' => 'A-type crisp white main-sequence or giant star',
      'F' => 'F-type warm yellow-white star',
      'G' => 'G-type yellow Sun-like star',
      'K' => 'K-type cool amber-orange star',
      'M' => 'M-type cool ruby-red star',
      _ => null,
    };
  }

  static CelestialObservingDetails forStar(Star star) {
    final mag = star.apparentMagnitude;
    final equipment = mag <= 4.0
        ? 'Naked eye'
        : (mag <= 5.8
              ? 'Dark sky / eye'
              : (mag <= 6.5 ? 'Binoculars' : 'Small telescope'));
    final sky = mag <= 3.0
        ? 'Visible even in cities'
        : (mag <= 5.5
              ? 'Suburban to rural sky'
              : 'Rural dark sky or optics');
    final temp = estimateTemperatureKelvin(star.colorIndexBv);
    final specDesc = spectralDescription(star);

    double? absMag;
    if (star.distanceLy != null && star.distanceLy! > 0) {
      final distPc = star.distanceLy! / 3.26156;
      absMag = mag - 5.0 * (math.log(distPc) / math.ln10 - 1.0);
    }

    double? totalPm;
    if (star.properMotionRaMasYr != null && star.properMotionDecMasYr != null) {
      totalPm = math.sqrt(
        star.properMotionRaMasYr! * star.properMotionRaMasYr! +
            star.properMotionDecMasYr! * star.properMotionDecMasYr!,
      );
    }

    final tip = mag >= 5.5
        ? 'Use this Hipparcos reference star for telescope star-hopping: center the nearest bright landmark first, then step inward at low power (25–32 mm eyepiece).'
        : 'Wait until the star reaches higher altitude above the horizon haze to see its cleanest spectral color tint and sharpest Airy disc.';

    return CelestialObservingDetails(
      equipmentLabel: equipment,
      skyCondition: sky,
      bestSeason: bestSeasonForRa(star.rightAscension),
      typeSummary: specDesc ?? 'Catalogue star (Hipparcos J2000)',
      observingTip: tip,
      estimatedTempKelvin: temp,
      spectralSummary: specDesc,
      absoluteMagnitude: absMag,
      properMotionTotalMasYr: totalPm,
    );
  }

  static CelestialObservingDetails forDeepSky(DeepSkyObject obj) {
    final typeLower = obj.objectType.toLowerCase();
    final mag = obj.apparentMagnitude;

    String equipment;
    if (obj.visibilityClass == 'featured' && (mag == null || mag <= 5.5)) {
      equipment = 'Binoculars / eye';
    } else if (mag != null && mag <= 7.5) {
      equipment = 'Binoculars / 3" scope';
    } else if (mag != null && mag <= 10.0) {
      equipment = '4"–6" telescope';
    } else {
      equipment = '6"+ telescope';
    }

    final sky = (typeLower.contains('galaxy') || typeLower.contains('dark'))
        ? 'Bortle 1–4 dark sky'
        : (typeLower.contains('nebula')
              ? 'Dark sky (UHC filter helps)'
              : 'Suburban or darker sky');

    String tip;
    if (typeLower.contains('emission') || typeLower.contains('h ii')) {
      tip = 'An emission nebula glows from ionized hydrogen. Let your eyes dark-adapt for 20 minutes and try a UHC or O-III filter with averted vision to bring out outer wisps.';
    } else if (typeLower.contains('planetary')) {
      tip = 'Planetary nebulae are compact and bright. Start at low power to spot the greenish-blue disc, then step up magnification and try an O-III filter.';
    } else if (typeLower.contains('reflection')) {
      tip = 'Reflection nebulae scatter broadband starlight, so avoid narrowband filters—use clean dark skies and low magnification for best contrast.';
    } else if (typeLower.contains('supernova')) {
      tip = 'Supernova remnants appear delicate and wispy. Use wide-field low power and averted vision on a moonless night.';
    } else if (typeLower.contains('galaxy')) {
      tip = 'Galaxies fade quickly under light pollution. Use low-to-medium magnification, avoid moonlight, and sweep gently across the field to catch the soft core and halo.';
    } else if (typeLower.contains('globular')) {
      tip = 'Globular clusters reward extra magnification—start wide to frame the glow, then raise power until individual outer stars begin to resolve.';
    } else if (typeLower.contains('open')) {
      tip = 'Open clusters shine brightest at low power with a wide field of view so the surrounding star field frames the group.';
    } else if (typeLower.contains('dark')) {
      tip = 'Dark nebulae reveal themselves as crisp silhouettes against bright Milky Way star clouds—use very low power under Bortle 1–3 skies.';
    } else {
      tip = 'Observe on a moonless night once the object climbs above 25° altitude for maximum contrast against background sky glow.';
    }

    return CelestialObservingDetails(
      equipmentLabel: equipment,
      skyCondition: sky,
      bestSeason: bestSeasonForRa(obj.rightAscension),
      typeSummary: obj.objectType,
      observingTip: tip,
    );
  }

  static CelestialObservingDetails forConstellation(Constellation con) {
    return CelestialObservingDetails(
      equipmentLabel: 'Naked eye',
      skyCondition: 'Suburban to dark sky',
      bestSeason: bestSeasonForRa(con.centerRa),
      typeSummary: 'IAU Constellation · ${con.englishName}',
      observingTip:
          'Give your eyes 10–15 minutes away from bright screens to trace all ${con.lines.length} outline segments cleanly across the sky.',
    );
  }

  /// Short one-line visibility range summary suitable for the compact Sky Map card.
  static String compactWindowLine(
    PlanetVisibilitySchedule schedule, {
    required bool darkSkyOnly,
  }) {
    if (schedule.planets.isEmpty) return '';
    final w = schedule.planets.first;
    final now = schedule.windowStartUtc;

    String fmt(DateTime utc) {
      final local = utc.toLocal();
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }

    final activeDark = w.darkSkyIntervals
        .where((i) => i.contains(now) || i.startsAtWindowEdge)
        .firstOrNull;
    if (w.isVisibleNowDarkSky && activeDark != null) {
      if (activeDark.endsAtWindowEdge) {
        return 'Visible all night · Best ${fmt(w.peakTimeUtc)} (${w.peakAltitude.round()}°)';
      }
      return 'Visible until ${fmt(activeDark.endUtc)} · Best ${fmt(w.peakTimeUtc)} (${w.peakAltitude.round()}°)';
    }

    final spans = w.intervalsFor(darkSkyOnly: darkSkyOnly);
    if (spans.isNotEmpty) {
      final next = spans.first;
      return 'Visible ${fmt(next.startUtc)}–${fmt(next.endUtc)} · Best ${fmt(w.peakTimeUtc)} (${w.peakAltitude.round()}°)';
    }
    if (w.horizonIntervals.isNotEmpty) {
      final h = w.horizonIntervals.first;
      return 'Up in daylight ${fmt(h.startUtc)}–${fmt(h.endUtc)}';
    }
    return 'Below horizon for the next 24h';
  }
}
