import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:astro_track/astronomy/coordinate_transform.dart';
import 'package:astro_track/astronomy/sidereal_time.dart';
import 'package:astro_track/sensors/device_orientation_service.dart';
import 'package:astro_track/sensors/magnetic_declination.dart';

void main() {
  group('WMM2025 Magnetic Declination', () {
    final epoch2026 = DateTime.utc(2026, 6, 1);

    test('Matches expected global declination signs and magnitudes', () {
      // Seattle (~ +15°E)
      final seattle = MagneticDeclination.estimate(
        latitudeDeg: 47.6062,
        longitudeDeg: -122.3321,
        dateTime: epoch2026,
      );
      expect(seattle, inInclusiveRange(10.0, 20.0));

      // New York (~ -13°W)
      final nyc = MagneticDeclination.estimate(
        latitudeDeg: 40.7128,
        longitudeDeg: -74.0060,
        dateTime: epoch2026,
      );
      expect(nyc, inInclusiveRange(-18.0, -8.0));

      // Tokyo (~ -8°W)
      final tokyo = MagneticDeclination.estimate(
        latitudeDeg: 35.6762,
        longitudeDeg: 139.6503,
        dateTime: epoch2026,
      );
      expect(tokyo, inInclusiveRange(-13.0, -3.0));

      // Sydney (~ +12.7°E)
      final sydney = MagneticDeclination.estimate(
        latitudeDeg: -33.8688,
        longitudeDeg: 151.2093,
        dateTime: epoch2026,
      );
      expect(sydney, inInclusiveRange(7.0, 18.0));

      // New Delhi (~ +1.2°E)
      final delhi = MagneticDeclination.estimate(
        latitudeDeg: 28.6139,
        longitudeDeg: 77.2090,
        dateTime: epoch2026,
      );
      expect(delhi, inInclusiveRange(-4.0, 6.0));
    });
  });

  group('Sidereal Time & Precession Matrix', () {
    test('GAST differs from GMST by bounded equation of the equinoxes', () {
      const jd = 2461041.5; // ~2026-01-01
      final eq = SiderealTime.equationOfEquinoxesDegrees(jd);
      expect(eq.abs(), lessThan(0.006)); // < ~22 arcsec
      final gmst = SiderealTime.greenwichMeanSiderealTime(jd);
      final gast = SiderealTime.greenwichApparentSiderealTime(jd);
      var diff = (gast - gmst) % 360.0;
      if (diff > 180.0) diff -= 360.0;
      if (diff < -180.0) diff += 360.0;
      expect(diff, closeTo(eq, 1e-9));
    });

    test('precessionMatrixJ2000 matches applyPrecessionJ2000', () {
      const t = 0.269; // ~late 2026
      final m = CoordinateTransform.precessionMatrixJ2000(t);
      const ra = 101.287;
      const dec = -16.716;

      final direct = CoordinateTransform.applyPrecessionJ2000(
        raDeg: ra,
        decDeg: dec,
        tCenturies: t,
      );

      final raRad = ra * math.pi / 180.0;
      final decRad = dec * math.pi / 180.0;
      final x0 = math.cos(decRad) * math.cos(raRad);
      final y0 = math.cos(decRad) * math.sin(raRad);
      final z0 = math.sin(decRad);
      final x3 = m.m00 * x0 + m.m01 * y0 + m.m02 * z0;
      final y3 = m.m10 * x0 + m.m11 * y0 + m.m12 * z0;
      final z3 = m.m20 * x0 + m.m21 * y0 + m.m22 * z0;
      final matDec = math.asin(z3.clamp(-1.0, 1.0)) * 180.0 / math.pi;
      var matRa = math.atan2(y3, x3) * 180.0 / math.pi;
      if (matRa < 0) matRa += 360.0;

      expect(matRa, closeTo(direct.rightAscension, 1e-9));
      expect(matDec, closeTo(direct.declination, 1e-9));
    });

    test('atmospheric refraction scales with pressure and temperature', () {
      final seaLevel = CoordinateTransform.addAtmosphericRefraction(0.0);
      final highAlt = CoordinateTransform.addAtmosphericRefraction(
        0.0,
        pressureMbar: 700.0,
        temperatureC: 10.0,
      );
      expect(highAlt, lessThan(seaLevel));
      expect(highAlt, greaterThan(0.0));
    });
  });

  group('3D Gyroscope Sensor Fusion', () {
    test('Turning right (negative gyro Y) increases azimuth smoothly', () {
      final service = DeviceOrientationService();
      service.lookAt(azimuth: 0.0, altitude: 0.0);
      service.setTracking(true);

      // 1 rad/s right turn for 0.2s ≈ +11.46° azimuth
      service.processGyroscopeData(0.0, -1.0, 0.0, deltaSeconds: 0.2);
      expect(service.azimuth, closeTo(11.46, 0.5));
      expect(service.altitude, closeTo(0.0, 0.5));
    });

    test('Tilting up (positive gyro X) increases altitude smoothly', () {
      final service = DeviceOrientationService();
      service.lookAt(azimuth: 90.0, altitude: 10.0);
      service.setTracking(true);

      service.processGyroscopeData(0.5, 0.0, 0.0, deltaSeconds: 0.2);
      expect(service.altitude, closeTo(15.73, 0.5));
    });

    test('setMagneticDeclination shifts true azimuth while leaving compassAzimuth raw', () {
      final service = DeviceOrientationService();
      service.processCompassData(100.0, accuracy: 10.0);
      service.setMagneticDeclination(15.0);

      expect(service.compassAzimuth, closeTo(100.0, 0.1));
      expect(service.azimuth, closeTo(115.0, 0.5));
    });
  });
}
