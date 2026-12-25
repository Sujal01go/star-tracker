import 'dart:math' as math;

/// Offline geomagnetic declination estimator using the official WMM2025
/// (NOAA/BGS, epoch 2025.0–2030.0) spherical harmonic Gauss coefficients
/// through degree 3.
///
/// Positive declination means magnetic north lies **East** of true north:
/// `trueHeading = (magneticHeading + declination) mod 360`.
class MagneticDeclination {
  static const double _epochYear = 2025.0;
  static const double _earthRadiusKm = 6371.2;
  static const int _maxDegree = 3;

  // Schmidt semi-normalized main field coefficients (nT) and linear secular
  // variation (nT/yr) from WMM2025.COF for n = 1..3.
  static const List<List<double>> _g = [
    [0.0],
    [-29351.8, -1410.8],
    [-2556.6, 2951.1, 1649.3],
    [1361.0, -2404.1, 1243.8, 453.6],
  ];
  static const List<List<double>> _h = [
    [0.0],
    [0.0, 4545.4],
    [0.0, -3133.6, -815.1],
    [0.0, -56.6, 237.5, -549.5],
  ];
  static const List<List<double>> _dg = [
    [0.0],
    [12.0, 9.7],
    [-11.6, -5.2, -8.0],
    [-1.3, -4.2, 0.4, -15.6],
  ];
  static const List<List<double>> _dh = [
    [0.0],
    [0.0, -21.5],
    [0.0, -27.7, -12.1],
    [0.0, 4.9, -0.3, -4.1],
  ];

  /// Estimates magnetic declination in degrees for [latitudeDeg] (-90..90),
  /// [longitudeDeg] (-180..180, East positive), optional [altitudeMeters],
  /// and optional observation [dateTime] (defaults to current UTC date).
  static double estimate({
    required double latitudeDeg,
    required double longitudeDeg,
    double altitudeMeters = 0.0,
    DateTime? dateTime,
  }) {
    final dt = (dateTime ?? DateTime.now()).toUtc();
    final decimalYear =
        dt.year +
        ((dt.difference(DateTime.utc(dt.year, 1, 1)).inSeconds) /
            (365.2425 * 86400.0));
    // Clamp extrapolation gently to avoid unbounded secular drift far outside
    // the WMM2025 validity window.
    final yearsFromEpoch = (decimalYear - _epochYear).clamp(-5.0, 10.0);

    // Clamp away from exact geographic poles where North/East basis is singular.
    final latDeg = latitudeDeg.clamp(-89.5, 89.5);
    final phi = latDeg * math.pi / 180.0; // geocentric latitude approximation
    final lambda = longitudeDeg * math.pi / 180.0;
    final sinPhi = math.sin(phi);
    final cosPhi = math.cos(phi);

    final radiusKm = _earthRadiusKm + (altitudeMeters / 1000.0);
    final ratio = _earthRadiusKm / radiusKm;

    // Precompute cos(m * lambda) and sin(m * lambda).
    final cosML = List<double>.filled(_maxDegree + 1, 1.0);
    final sinML = List<double>.filled(_maxDegree + 1, 0.0);
    for (int m = 1; m <= _maxDegree; m++) {
      cosML[m] = math.cos(m * lambda);
      sinML[m] = math.sin(m * lambda);
    }

    // Schmidt semi-normalized associated Legendre functions P_n^m(sinPhi)
    // and derivatives dP_n^m/d(colatitude) (with theta = pi/2 - phi).
    final p = List.generate(
      _maxDegree + 1,
      (n) => List<double>.filled(n + 1, 0.0),
    );
    final dp = List.generate(
      _maxDegree + 1,
      (n) => List<double>.filled(n + 1, 0.0),
    );

    p[0][0] = 1.0;
    dp[0][0] = 0.0;
    // Closed-form recursion in geocentric latitude (sin(theta) = cosPhi, cos(theta) = sinPhi).
    for (int n = 1; n <= _maxDegree; n++) {
      for (int m = 0; m <= n; m++) {
        if (n == m) {
          final factor = n == 1
              ? 1.0
              : math.sqrt((2.0 * n - 1.0) / (2.0 * n));
          p[n][m] = factor * cosPhi * p[n - 1][m - 1];
          dp[n][m] =
              factor * (cosPhi * dp[n - 1][m - 1] + sinPhi * p[n - 1][m - 1]);
        } else if (n == 1 && m == 0) {
          p[1][0] = sinPhi;
          dp[1][0] = -cosPhi;
        } else {
          final denom = math.sqrt((n * n - m * m).toDouble());
          final k = n > 1 && m <= n - 2
              ? math.sqrt(((n - 1) * (n - 1) - m * m).toDouble()) / denom
              : 0.0;
          final a = (2.0 * n - 1.0) / denom;
          p[n][m] = a * sinPhi * p[n - 1][m] - (k > 0 ? k * p[n - 2][m] : 0.0);
          dp[n][m] =
              a * (sinPhi * dp[n - 1][m] - cosPhi * p[n - 1][m]) -
              (k > 0 ? k * dp[n - 2][m] : 0.0);
        }
      }
    }

    double bx = 0.0; // Northward component (nT)
    double by = 0.0; // Eastward component (nT)

    double ratioPower = ratio * ratio; // (a/r)^2
    for (int n = 1; n <= _maxDegree; n++) {
      ratioPower *= ratio; // (a/r)^(n+2)
      for (int m = 0; m <= n; m++) {
        final gnm = _g[n][m] + _dg[n][m] * yearsFromEpoch;
        final hnm = _h[n][m] + _dh[n][m] * yearsFromEpoch;
        final trigSum = gnm * cosML[m] + hnm * sinML[m];
        final trigDeriv = gnm * sinML[m] - hnm * cosML[m];

        // B_north = -B_theta = +sum (a/r)^(n+2) * (g cos + h sin) * dP/dtheta
        bx += ratioPower * trigSum * dp[n][m];
        // B_east  = +B_phi   = (1/cosPhi) * sum (a/r)^(n+2) * m * (g sin - h cos) * P
        by += ratioPower * m * trigDeriv * p[n][m];
      }
    }
    by /= cosPhi;

    final declRad = math.atan2(by, bx);
    return declRad * 180.0 / math.pi;
  }
}
