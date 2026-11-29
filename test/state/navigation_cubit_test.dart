import 'package:camera_trap_app/core/geo.dart';
import 'package:camera_trap_app/data/fake/fake_compass_service.dart';
import 'package:camera_trap_app/data/fake/fake_location_service.dart';
import 'package:camera_trap_app/data/location/compass_service.dart';
import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:camera_trap_app/state/navigation_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

GpsFix fix(double latitude, {double accuracy = 5}) => GpsFix(
  point: (latitude: latitude, longitude: 19.9),
  accuracyMeters: accuracy,
  time: DateTime(2026, 11, 29),
);

/// Lets the fakes' streams deliver what was emitted.
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  late FakeLocationService gps;
  late FakeCompassService compass;

  setUp(() {
    gps = FakeLocationService();
    compass = FakeCompassService();
  });

  NavigationCubit cubit({double smoothing = 0.2, double minChange = 0.5}) {
    final cubit = NavigationCubit(
      location: gps,
      compass: compass,
      targetId: 'cam-1',
      smoothing: smoothing,
      minHeadingChange: minChange,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  test('starts checking, with no position or heading', () {
    final state = cubit().state;

    expect(state.targetId, 'cam-1');
    expect(state.availability, isNull);
    expect(state.fix, isNull);
    expect(state.heading, isNull);
    expect(state.compassAvailable, isTrue);
  });

  group('GPS', () {
    test('ready: the GPS starts and positions come in', () async {
      final navigation = cubit();

      await navigation.start();
      await settle();
      expect(navigation.state.gpsReady, isTrue);
      expect(gps.isListening, isTrue);

      gps.emit(fix(50.06));
      await settle();
      expect(navigation.state.fix, fix(50.06));

      gps.emit(fix(50.07));
      await settle();
      expect(navigation.state.fix, fix(50.07), reason: 'the latest one');
    });

    test('without permission the GPS stays off until allowed', () async {
      gps
        ..availabilityResult = LocationAvailability.permissionRequired
        ..afterRequest = LocationAvailability.ready;
      final navigation = cubit();

      await navigation.start();
      expect(
        navigation.state.availability,
        LocationAvailability.permissionRequired,
      );
      expect(gps.isListening, isFalse);
      expect(gps.permissionRequests, 0, reason: 'not asked unprompted');

      await navigation.requestPermission();

      expect(gps.permissionRequests, 1);
      expect(navigation.state.gpsReady, isTrue);
      expect(gps.isListening, isTrue);
    });

    test('openSettings opens the page for the current problem', () async {
      gps.availabilityResult = LocationAvailability.serviceOff;
      final navigation = cubit();
      await navigation.start();

      await navigation.openSettings();

      expect(gps.openedSettings, [LocationAvailability.serviceOff]);
    });

    test('openSettings does nothing when the GPS is fine', () async {
      final navigation = cubit();
      await navigation.start();

      await navigation.openSettings();

      expect(gps.openedSettings, isEmpty);
    });

    test('recheck starts the GPS once it was switched on', () async {
      gps.availabilityResult = LocationAvailability.serviceOff;
      final navigation = cubit();
      await navigation.start();
      expect(gps.isListening, isFalse);

      gps.availabilityResult = LocationAvailability.ready;
      await navigation.recheck();

      expect(navigation.state.gpsReady, isTrue);
      expect(gps.isListening, isTrue);
    });

    test('recheck stops the GPS when it was switched off', () async {
      final navigation = cubit();
      await navigation.start();
      expect(gps.isListening, isTrue);

      gps.availabilityResult = LocationAvailability.serviceOff;
      await navigation.recheck();

      expect(navigation.state.availability, LocationAvailability.serviceOff);
      expect(gps.isListening, isFalse);
    });

    test('rechecking while ready keeps one GPS subscription', () async {
      final navigation = cubit();
      await navigation.start();

      await navigation.recheck();
      gps.emit(fix(50.06));
      await settle();
      expect(navigation.state.fix, fix(50.06));

      // A second subscription would be left running here.
      gps.availabilityResult = LocationAvailability.serviceOff;
      await navigation.recheck();
      expect(gps.isListening, isFalse);
    });

    test('a GPS error stops it until recheck', () async {
      final navigation = cubit();
      await navigation.start();
      gps.emit(fix(50.06));
      await settle();

      gps.emitError(StateError('location switched off'));
      await settle();

      expect(navigation.state.gpsFailed, isTrue);
      expect(navigation.state.fix, fix(50.06), reason: 'last one kept');
      expect(gps.isListening, isFalse);

      await navigation.recheck();

      expect(navigation.state.gpsFailed, isFalse);
      expect(gps.isListening, isTrue);
    });
  });

  group('compass', () {
    test('the first reading is taken as it is', () async {
      final navigation = cubit();
      await navigation.start();

      compass.emit(const CompassReading(heading: 42));
      await settle();

      expect(navigation.state.heading, closeTo(42, 1e-9));
    });

    test('later readings are smoothed', () async {
      final navigation = cubit(smoothing: 0.5);
      await navigation.start();
      compass.emit(const CompassReading(heading: 0));
      await settle();

      compass.emit(const CompassReading(heading: 90));
      await settle();

      final heading = navigation.state.heading!;
      expect(heading, greaterThan(0));
      expect(heading, lessThan(90));
    });

    test('smoothing across north stays near north', () async {
      final navigation = cubit(smoothing: 0.5);
      await navigation.start();
      compass.emit(const CompassReading(heading: 350));
      await settle();

      compass.emit(const CompassReading(heading: 10));
      await settle();

      expect(signedAngleDelta(0, navigation.state.heading!).abs(), lessThan(1));
    });

    test('changes smaller than the threshold are not emitted', () async {
      final navigation = cubit(smoothing: 1, minChange: 2);
      await navigation.start();
      compass.emit(const CompassReading(heading: 100));
      await settle();
      final states = <NavigationState>[];
      final subscription = navigation.stream.listen(states.add);

      compass.emit(const CompassReading(heading: 101));
      await settle();
      expect(states, isEmpty);

      compass.emit(const CompassReading(heading: 103));
      await settle();
      expect(states.single.heading, closeTo(103, 1e-9));
      await subscription.cancel();
    });

    test('needing calibration is passed on, even without moving', () async {
      final navigation = cubit();
      await navigation.start();
      compass.emit(const CompassReading(heading: 100));
      await settle();

      compass.emit(const CompassReading(heading: 100, needsCalibration: true));
      await settle();
      expect(navigation.state.needsCalibration, isTrue);

      compass.emit(const CompassReading(heading: 100));
      await settle();
      expect(navigation.state.needsCalibration, isFalse);
    });

    test('a phone without compass is reported, with no heading', () async {
      compass = FakeCompassService(hasCompass: false);
      final navigation = cubit();

      await navigation.start();
      await settle();

      expect(navigation.state.compassAvailable, isFalse);
      expect(navigation.state.heading, isNull);
    });

    test('a compass that shows up late is used, from scratch', () async {
      final navigation = cubit(smoothing: 0.2);
      await navigation.start();
      compass.emit(const CompassReading(heading: 10));
      await settle();
      compass.emit(null);
      await settle();
      expect(navigation.state.compassAvailable, isFalse);
      expect(navigation.state.heading, isNull);

      compass.emit(const CompassReading(heading: 200));
      await settle();

      expect(navigation.state.compassAvailable, isTrue);
      expect(
        navigation.state.heading,
        closeTo(200, 1e-9),
        reason: 'not smoothed together with the old 10°',
      );
    });

    test('works without the GPS', () async {
      gps.availabilityResult = LocationAvailability.permissionDeniedForever;
      final navigation = cubit();
      await navigation.start();

      compass.emit(const CompassReading(heading: 42));
      await settle();

      expect(navigation.state.heading, closeTo(42, 1e-9));
    });
  });

  test(
    'selectTarget switches the camera, keeping position and heading',
    () async {
      final navigation = cubit();
      await navigation.start();
      gps.emit(fix(50.06));
      compass.emit(const CompassReading(heading: 42));
      await settle();

      navigation.selectTarget('cam-2');

      expect(navigation.state.targetId, 'cam-2');
      expect(navigation.state.fix, fix(50.06));
      expect(navigation.state.heading, closeTo(42, 1e-9));
    },
  );

  test('closing turns the GPS and compass off', () async {
    final navigation = NavigationCubit(
      location: gps,
      compass: compass,
      targetId: 'cam-1',
    );
    await navigation.start();
    expect(gps.isListening, isTrue);
    expect(compass.isListening, isTrue);

    await navigation.close();
    await settle();

    expect(gps.isListening, isFalse);
    expect(compass.isListening, isFalse);
  });

  test('start twice listens to the compass once', () async {
    final navigation = cubit(smoothing: 1, minChange: 0);
    await navigation.start();
    await navigation.start();
    final states = <NavigationState>[];
    final subscription = navigation.stream.listen(states.add);

    compass.emit(const CompassReading(heading: 42));
    await settle();

    expect(states, hasLength(1));
    await subscription.cancel();
  });
}
