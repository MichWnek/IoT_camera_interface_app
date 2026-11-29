import 'package:camera_trap_app/core/geo.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const krakow = (latitude: 50.0647, longitude: 19.9450);
  const warsaw = (latitude: 52.2297, longitude: 21.0122);
  const origin = (latitude: 0.0, longitude: 0.0);

  group('distanceMeters', () {
    test('Kraków to Warsaw is about 252 km', () {
      expect(distanceMeters(krakow, warsaw), closeTo(251977, 100));
    });

    test('is the same both ways', () {
      expect(distanceMeters(warsaw, krakow), distanceMeters(krakow, warsaw));
    });

    test('one degree of latitude is about 111.2 km', () {
      expect(
        distanceMeters(origin, (latitude: 1.0, longitude: 0.0)),
        closeTo(111195, 1),
      );
    });

    test('a short walk is measured to the metre', () {
      // The two fake cameras, about 1 km apart.
      expect(
        distanceMeters(
          (latitude: 50.0680, longitude: 19.9120),
          (latitude: 50.0612, longitude: 19.9205),
        ),
        closeTo(969.5, 1),
      );
    });

    test('the same point is 0 m away', () {
      expect(distanceMeters(krakow, krakow), 0);
    });
  });

  group('initialBearingDegrees', () {
    test('points the right way along the cardinal directions', () {
      expect(
        initialBearingDegrees(origin, (latitude: 1.0, longitude: 0.0)),
        closeTo(0, 1e-9),
      );
      expect(
        initialBearingDegrees(origin, (latitude: 0.0, longitude: 1.0)),
        closeTo(90, 1e-9),
      );
      expect(
        initialBearingDegrees(origin, (latitude: -1.0, longitude: 0.0)),
        closeTo(180, 1e-9),
      );
      expect(
        initialBearingDegrees(origin, (latitude: 0.0, longitude: -1.0)),
        closeTo(270, 1e-9),
      );
    });

    test('Warsaw is north-north-east of Kraków, and back is SSW', () {
      expect(initialBearingDegrees(krakow, warsaw), closeTo(16.77, 0.01));
      expect(initialBearingDegrees(warsaw, krakow), closeTo(197.60, 0.01));
    });

    test('a north-west target is between 270 and 360, not negative', () {
      final bearing = initialBearingDegrees(
        (latitude: 50.0612, longitude: 19.9205),
        (latitude: 50.0680, longitude: 19.9120),
      );
      expect(bearing, closeTo(321.26, 0.01));
    });
  });

  group('normalizeDegrees', () {
    test('wraps into 0 ≤ x < 360', () {
      expect(normalizeDegrees(0), 0);
      expect(normalizeDegrees(360), 0);
      expect(normalizeDegrees(370), 10);
      expect(normalizeDegrees(-90), 270);
      expect(normalizeDegrees(-720), 0);
      expect(normalizeDegrees(-1e-15), lessThan(360));
    });
  });

  group('signedAngleDelta', () {
    test('turns right with a positive angle', () {
      expect(signedAngleDelta(10, 45), 35);
    });

    test('turns left with a negative angle', () {
      expect(signedAngleDelta(45, 10), -35);
    });

    test('takes the short way across north', () {
      expect(signedAngleDelta(350, 10), 20);
      expect(signedAngleDelta(10, 350), -20);
    });

    test('directly behind is +180, not -180', () {
      expect(signedAngleDelta(0, 180), 180);
      expect(signedAngleDelta(90, 270), 180);
    });

    test('facing the target is 0', () {
      expect(signedAngleDelta(123, 123), 0);
    });
  });

  group('HeadingSmoother', () {
    test('has no value before the first reading', () {
      expect(HeadingSmoother().value, isNull);
    });

    test('takes the first reading as it is', () {
      expect(HeadingSmoother().add(42), closeTo(42, 1e-9));
    });

    test('moves only part of the way towards a new reading', () {
      final smoother = HeadingSmoother(smoothing: 0.5)..add(0);

      final smoothed = smoother.add(90);

      expect(smoothed, greaterThan(0));
      expect(smoothed, lessThan(90));
    });

    test('crossing north stays near north, not 180°', () {
      final smoother = HeadingSmoother(smoothing: 0.5)..add(359);

      final smoothed = smoother.add(1);

      // Exactly halfway is 0°; the bug this guards against gives 180°.
      expect(signedAngleDelta(0, smoothed).abs(), lessThan(1e-9));
    });

    test('settles on a steady heading', () {
      final smoother = HeadingSmoother()..add(10);
      for (var i = 0; i < 100; i++) {
        smoother.add(350);
      }
      expect(smoother.value, closeTo(350, 1e-6));
    });

    test('smoothing 1 follows readings exactly', () {
      final smoother = HeadingSmoother(smoothing: 1)..add(10);
      expect(smoother.add(200), closeTo(200, 1e-9));
    });

    test('reset forgets the history', () {
      final smoother = HeadingSmoother()..add(10);

      smoother.reset();

      expect(smoother.value, isNull);
      expect(smoother.add(200), closeTo(200, 1e-9));
    });
  });

  group('formatDistance', () {
    test('metres below 1 km, rounded', () {
      expect(formatDistance(0), '0 m');
      expect(formatDistance(8.4), '8 m');
      expect(formatDistance(849.6), '850 m');
    });

    test('kilometres with one decimal from 1 km', () {
      expect(formatDistance(1000), '1.0 km');
      expect(formatDistance(1234), '1.2 km');
      expect(formatDistance(12500), '12.5 km');
    });

    test('just under 1 km that rounds up shows as km, not "1000 m"', () {
      expect(formatDistance(999.6), '1.0 km');
    });
  });

  test('CameraLocation.point feeds the geo functions', () {
    const location = CameraLocation(latitude: 50.0647, longitude: 19.9450);
    expect(location.point, krakow);
    expect(distanceMeters(location.point, warsaw), closeTo(251977, 100));
  });
}
