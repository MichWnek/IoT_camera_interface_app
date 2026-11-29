import 'dart:async';

import 'package:camera_trap_app/data/location/compass_service.dart';
import 'package:camera_trap_app/data/location/flutter_compass_service.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('reportMissingCompass', () {
    const silence = Duration(milliseconds: 30);

    test('passes readings on, with no null while they come', () async {
      final sensor = StreamController<CompassReading>();
      final received = <CompassReading?>[];
      final subscription = reportMissingCompass(
        sensor.stream,
        after: silence,
      ).listen(received.add);

      sensor.add(const CompassReading(heading: 10));
      await Future<void>.delayed(silence * 2);

      expect(received, [const CompassReading(heading: 10)]);
      await subscription.cancel();
    });

    test('reports null when the sensor stays silent', () async {
      final sensor = StreamController<CompassReading>();
      final received = <CompassReading?>[];
      final subscription = reportMissingCompass(
        sensor.stream,
        after: silence,
      ).listen(received.add);

      await Future<void>.delayed(silence * 2);
      expect(received, [null]);

      // A late reading still gets through.
      sensor.add(const CompassReading(heading: 90));
      await Future<void>.delayed(Duration.zero);
      expect(received, [null, const CompassReading(heading: 90)]);
      await subscription.cancel();
    });

    test('cancelling stops listening to the sensor', () async {
      final sensor = StreamController<CompassReading>();
      final subscription = reportMissingCompass(
        sensor.stream,
        after: silence,
      ).listen((_) {});
      expect(sensor.hasListener, isTrue);

      await subscription.cancel();

      expect(sensor.hasListener, isFalse);
    });
  });

  group('FlutterCompassService.readingFrom', () {
    test('a calibrated reading', () {
      final reading = FlutterCompassService.readingFrom(
        CompassEvent.fromList([123.0, 0.0, 15.0]),
      );
      expect(reading, const CompassReading(heading: 123));
    });

    test('a negative heading is turned into 0–360', () {
      final reading = FlutterCompassService.readingFrom(
        CompassEvent.fromList([-90.0, 0.0, 15.0]),
      );
      expect(reading?.heading, 270);
    });

    test('an unreliable sensor (accuracy -1) needs calibration', () {
      final reading = FlutterCompassService.readingFrom(
        CompassEvent.fromList([45.0, 0.0, -1.0]),
      );
      expect(
        reading,
        const CompassReading(heading: 45, needsCalibration: true),
      );
    });

    test('no heading is no reading', () {
      expect(
        FlutterCompassService.readingFrom(CompassEvent.fromList(null)),
        isNull,
      );
    });
  });
}
