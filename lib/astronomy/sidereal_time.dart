import 'dart:math' as math;
import 'astronomical_time.dart';
import 'spherical_geometry.dart';

/// Calculations for Greenwich Mean Sidereal Time (GMST), Apparent Sidereal
/// Time (GAST with nutation), and Local Sidereal Time (LST).
class SiderealTime {
  /// Computes the Greenwich Mean Sidereal Time (GMST) in degrees [0, 360)
  /// for a given Julian Date [jd].
  ///
  /// Uses the IAU standard formula:
  /// T = (JD - 2451545.0) / 36525
  /// GMST = 280.46061837
  ///        + 360.98564736629 * (JD - 2451545.0)
  ///        + 0.000387933 * T^2
  ///        - T^3 / 38710000
  static double greenwichMeanSiderealTime(double jd) {
    final double d = jd - AstronomicalTime.j2000Epoch;
    final double t = d / AstronomicalTime.daysPerJulianCentury;

    final double gmstDeg =
        280.46061837 +
        (360.98564736629 * d) +
        (0.000387933 * t * t) -
        ((t * t * t) / 38710000.0);

    return SphericalGeometry.normalizeDegrees360(gmstDeg);
  }

  /// Computes the equation of the equinoxes (GAST - GMST) in degrees using
  /// Meeus Ch. 22 leading nutation terms (accurate to ~0.5 arcseconds).
  static double equationOfEquinoxesDegrees(double jd) {
    final t = AstronomicalTime.julianCenturiesJ2000(jd);
    final omegaDeg = 125.04452 - 1934.136261 * t; // Moon's ascending node
    final lSunDeg = 280.4665 + 36000.7698 * t; // Mean longitude of Sun
    final lMoonDeg = 218.3165 + 481267.8813 * t; // Mean longitude of Moon

    final omega = SphericalGeometry.toRadians(omegaDeg);
    final twoLSun = SphericalGeometry.toRadians(2.0 * lSunDeg);
    final twoLMoon = SphericalGeometry.toRadians(2.0 * lMoonDeg);
    final twoOmega = SphericalGeometry.toRadians(2.0 * omegaDeg);

    // Nutation in longitude Δψ in arcseconds
    final deltaPsiArcsec =
        (-17.20 * math.sin(omega)) -
        (1.32 * math.sin(twoLSun)) -
        (0.23 * math.sin(twoLMoon)) +
        (0.21 * math.sin(twoOmega));

    // Nutation in obliquity Δε in arcseconds
    final deltaEpsArcsec =
        (9.20 * math.cos(omega)) +
        (0.57 * math.cos(twoLSun)) +
        (0.10 * math.cos(twoLMoon)) -
        (0.09 * math.cos(twoOmega));

    // Mean obliquity ε0 in degrees (Laskar/IAU approximation)
    final eps0Deg = 23.43929111 - (46.8150 * t) / 3600.0;
    final trueEpsRad = SphericalGeometry.toRadians(
      eps0Deg + (deltaEpsArcsec / 3600.0),
    );

    return (deltaPsiArcsec * math.cos(trueEpsRad)) / 3600.0;
  }

  /// Computes Greenwich Apparent Sidereal Time (GAST = GMST + Δψ·cos(ε))
  /// in degrees [0, 360) for a given Julian Date [jd].
  static double greenwichApparentSiderealTime(double jd) {
    return SphericalGeometry.normalizeDegrees360(
      greenwichMeanSiderealTime(jd) + equationOfEquinoxesDegrees(jd),
    );
  }

  /// Computes Greenwich Mean Sidereal Time (GMST) in hours [0, 24).
  static double greenwichMeanSiderealTimeHours(double jd) {
    return greenwichMeanSiderealTime(jd) / 15.0;
  }

  /// Computes Local Sidereal Time (LST) in degrees [0, 360) for a given
  /// GMST in degrees and observer longitude in degrees (East-positive).
  ///
  /// LST = GMST + observerLongitude
  static double localSiderealTime(double gmstDeg, double longitudeEastDeg) {
    final double lstDeg = gmstDeg + longitudeEastDeg;
    return SphericalGeometry.normalizeDegrees360(lstDeg);
  }

  /// Convenience method: Computes Local Sidereal Time (LST) in degrees [0, 360)
  /// directly from a UTC [DateTime] and observer longitude (East-positive).
  static double localSiderealTimeFromDateTime(
    DateTime utcDateTime,
    double longitudeEastDeg,
  ) {
    final jd = AstronomicalTime.julianDate(utcDateTime);
    final gmst = greenwichMeanSiderealTime(jd);
    return localSiderealTime(gmst, longitudeEastDeg);
  }

  /// Computes Local Hour Angle (H) in degrees for a celestial object with
  /// Right Ascension [raDeg] (in degrees) given Local Sidereal Time [lstDeg]:
  ///
  /// H = LST - RA
  /// Normalized to [0, 360) or [-180, +180].
  static double hourAngleDegrees(double lstDeg, double raDeg) {
    return SphericalGeometry.normalizeDegrees360(lstDeg - raDeg);
  }

  /// Computes Local Hour Angle (H) normalized to [-180, +180] degrees.
  /// Negative values indicate the object is East of the meridian (rising),
  /// Positive values indicate the object is West of the meridian (setting).
  static double hourAngleSignedDegrees(double lstDeg, double raDeg) {
    return SphericalGeometry.normalizeDegrees180(lstDeg - raDeg);
  }
}
