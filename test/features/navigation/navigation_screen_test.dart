import 'dart:math' as math;

import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/fake/fake_compass_service.dart';
import 'package:camera_trap_app/data/fake/fake_location_service.dart';
import 'package:camera_trap_app/data/location/compass_service.dart';
import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/features/navigation/view/navigation_screen.dart';
import 'package:camera_trap_app/features/navigation/widgets/compass_dial.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

// The tests' own cameras, not FakeCameraService.sampleCameras(): the sample
// locations get moved for testing on a phone near home, and the distances
// and bearings below must not change with them.
final _camera1 = CameraTrap(
  id: 'cam-1',
  name: 'Camera 1',
  bleMac: 'cam-1',
  location: const CameraLocation(latitude: 50.0680, longitude: 19.9120),
);
final _camera2 = CameraTrap(
  id: 'cam-2',
  name: 'Camera 2',
  bleMac: 'cam-2',
  location: const CameraLocation(latitude: 50.0612, longitude: 19.9205),
);
final _camera3 = CameraTrap(id: 'cam-3', name: 'Camera 3', bleMac: 'cam-3');
final _cameras = [_camera1, _camera2, _camera3];

/// From here Camera 1 is 351 m away at 322° (NW) and Camera 2 is 619 m away
/// at 141° (SE), worked out once with geo.dart and checked on a map.
GpsFix _fix({
  double latitude = 50.0655,
  double longitude = 19.9150,
  double accuracy = 8,
}) => GpsFix(
  point: (latitude: latitude, longitude: longitude),
  accuracyMeters: accuracy,
  time: DateTime(2026, 11, 29, 12),
);

/// Opens the navigation screen from a launcher page, so leaving it can be
/// tested.
///
/// Not pumpAndSettle, here or in the tests: while waiting for a fix a
/// spinner turns for ever.
Future<void> pumpNavigation(
  WidgetTester tester, {
  FakeLocationService? location,
  FakeCompassService? compass,
  String? cameraId,
}) async {
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<LocationService>.value(
          value: location ?? FakeLocationService(),
        ),
        RepositoryProvider<CompassService>.value(
          value: compass ?? FakeCompassService(),
        ),
      ],
      child: BlocProvider(
        create: (_) => CamerasCubit(InMemoryCameraRepository(_cameras))..load(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () =>
                    Navigator.of(context)
                        .push(NavigationScreen.route(cameraId ?? _camera1.id)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.text('open'));
  await settle(tester);
}

/// Long enough for the page transition and the fakes' async answers.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Finder byKey(String key) => find.byKey(Key(key));

String? textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey(key)).data;

Finder marker(String id) => find.byKey(ValueKey('dial_marker_$id'));

/// Where marker [id] appears, in degrees clockwise from the top of the dial.
double screenAngle(WidgetTester tester, String id) {
  final center = tester.getCenter(find.byType(CompassDial));
  final offset = tester.getCenter(marker(id)) - center;
  return (math.atan2(offset.dx, -offset.dy) * 180 / math.pi + 360) % 360;
}

void main() {
  testWidgets('waits for the GPS, then shows the distance, bearing and '
      'accuracy to the target', (tester) async {
    final gps = FakeLocationService();
    await pumpNavigation(tester, location: gps);

    expect(find.text('Camera 1'), findsOneWidget, reason: 'the title');
    expect(byKey('nav_waiting'), findsOneWidget);
    expect(marker(_camera1.id), findsNothing, reason: 'no fix, no bearing');
    expect(gps.isListening, isTrue);

    gps.emit(_fix());
    await settle(tester);

    expect(byKey('nav_waiting'), findsNothing);
    expect(textOf(tester, 'nav_distance'), '350 m');
    expect(textOf(tester, 'nav_bearing'), '322° NW');
    expect(textOf(tester, 'nav_accuracy'), 'GPS ±8 m');
  });

  testWidgets('the distance follows the phone as it moves', (tester) async {
    final gps = FakeLocationService();
    await pumpNavigation(tester, location: gps);

    gps.emit(_fix());
    await settle(tester);
    expect(textOf(tester, 'nav_distance'), '350 m');

    // 100 m further north: Camera 1 is now 178 m north and 214 m west.
    gps.emit(_fix(latitude: 50.0664));
    await settle(tester);
    expect(textOf(tester, 'nav_distance'), '280 m');
  });

  group('which way to turn', () {
    // Camera 1 is at 322°.
    for (final (heading, direction, dotAngle) in [
      (322.0, 'Straight ahead', 0.4),
      (315.0, 'Straight ahead', 7.4), // within ±10°
      (232.0, 'Turn 90° right', 90.4),
      (52.0, 'Turn 90° left', 270.4),
    ]) {
      testWidgets('facing $heading°: "$direction", the dot at $dotAngle°', (
        tester,
      ) async {
        final gps = FakeLocationService();
        final compass = FakeCompassService();
        await pumpNavigation(tester, location: gps, compass: compass);

        gps.emit(_fix());
        // The first reading is taken as it is, unsmoothed.
        compass.emit(CompassReading(heading: heading));
        await settle(tester);

        expect(textOf(tester, 'nav_direction'), direction);
        expect(screenAngle(tester, _camera1.id), closeTo(dotAngle, 0.5));
      });
    }
  });

  testWidgets('closer than the GPS accuracy, it says to look around', (
    tester,
  ) async {
    final gps = FakeLocationService();
    await pumpNavigation(tester, location: gps);

    // About 9 m from Camera 1, with ±15 m accuracy.
    gps.emit(_fix(latitude: 50.06808, longitude: 19.91200, accuracy: 15));
    await settle(tester);

    expect(textOf(tester, 'nav_distance'), '< 10 m');
    expect(
      textOf(tester, 'nav_direction'),
      "You're within GPS accuracy, look around",
    );
  });

  testWidgets('a weak GPS signal is pointed out', (tester) async {
    final gps = FakeLocationService();
    await pumpNavigation(tester, location: gps);

    gps.emit(_fix(accuracy: 45));
    await settle(tester);

    expect(textOf(tester, 'nav_accuracy'), 'GPS ±45 m (weak signal)');
  });

  group('other cameras', () {
    testWidgets('every camera with a location gets a dot; the target is '
        'Camera 1', (tester) async {
      final gps = FakeLocationService();
      await pumpNavigation(tester, location: gps);

      gps.emit(_fix());
      await settle(tester);

      final markers = tester
          .widget<CompassDial>(find.byType(CompassDial))
          .markers;
      expect(
        {for (final m in markers) m.id: m.isTarget},
        {_camera1.id: true, _camera2.id: false},
        reason: 'Camera 3 has no location',
      );
    });

    testWidgets('tapping another camera makes it the target', (tester) async {
      final gps = FakeLocationService();
      await pumpNavigation(tester, location: gps);
      gps.emit(_fix());
      await settle(tester);

      await tester.tap(marker(_camera2.id));
      await settle(tester);

      expect(find.text('Camera 2'), findsOneWidget, reason: 'the title');
      expect(textOf(tester, 'nav_distance'), '620 m');
      expect(textOf(tester, 'nav_bearing'), '141° SE');
      final markers = tester
          .widget<CompassDial>(find.byType(CompassDial))
          .markers;
      expect(markers.singleWhere((m) => m.isTarget).id, _camera2.id);
    });
  });

  testWidgets('a camera without a location says so', (tester) async {
    final gps = FakeLocationService();
    await pumpNavigation(tester, location: gps, cameraId: _camera3.id);
    gps.emit(_fix());
    await settle(tester);

    expect(byKey('nav_no_location'), findsOneWidget);
    expect(byKey('nav_distance'), findsNothing);
  });

  group('compass', () {
    testWidgets('without one, the dial is north-up and it says which '
        'compass direction to head', (tester) async {
      final gps = FakeLocationService();
      await pumpNavigation(
        tester,
        location: gps,
        compass: FakeCompassService(hasCompass: false),
      );
      gps.emit(_fix());
      await settle(tester);

      expect(byKey('nav_no_compass'), findsOneWidget);
      expect(textOf(tester, 'nav_direction'), 'Head NW');
      expect(screenAngle(tester, _camera1.id), closeTo(322.4, 0.5));
    });

    testWidgets('asks for calibration when the phone reports it unreliable, '
        'and stops asking once it is', (tester) async {
      final compass = FakeCompassService();
      await pumpNavigation(tester, compass: compass);

      compass.emit(const CompassReading(heading: 0, needsCalibration: true));
      await settle(tester);
      expect(byKey('nav_calibrate'), findsOneWidget);

      compass.emit(const CompassReading(heading: 0));
      await settle(tester);
      expect(byKey('nav_calibrate'), findsNothing);
    });
  });

  group('GPS problems', () {
    final action = byKey('nav_problem_action');

    testWidgets('no permission yet: asks for it, then starts', (tester) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.permissionRequired,
        afterRequest: LocationAvailability.ready,
      );
      await pumpNavigation(tester, location: gps);

      expect(gps.permissionRequests, 0, reason: 'only asks on a tap');
      expect(gps.isListening, isFalse);
      expect(find.text('Allow location'), findsOneWidget);

      await tester.tap(action);
      await settle(tester);

      expect(gps.permissionRequests, 1);
      expect(gps.isListening, isTrue);
      expect(byKey('nav_waiting'), findsOneWidget);
    });

    testWidgets('approximate only: asks for precise, or opens the settings', (
      tester,
    ) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.approximateOnly,
      );
      await pumpNavigation(tester, location: gps);

      expect(find.text('Allow precise location'), findsOneWidget);
      await tester.tap(action);
      await settle(tester);
      expect(gps.permissionRequests, 1);

      await tester.tap(byKey('nav_settings_button'));
      await settle(tester);
      expect(gps.openedSettings, [LocationAvailability.approximateOnly]);
    });

    testWidgets('denied for good: opens the app settings', (tester) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.permissionDeniedForever,
      );
      await pumpNavigation(tester, location: gps);

      expect(find.text('Open settings'), findsOneWidget);
      await tester.tap(action);
      await settle(tester);

      expect(gps.openedSettings, [
        LocationAvailability.permissionDeniedForever,
      ]);
      expect(gps.permissionRequests, 0);
    });

    testWidgets('location off: opens the settings, and starts once it is on '
        'when the app comes back', (tester) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.serviceOff,
      );
      await pumpNavigation(tester, location: gps);

      await tester.tap(action);
      await settle(tester);
      expect(gps.openedSettings, [LocationAvailability.serviceOff]);

      // The user switches location on and comes back to the app.
      gps.availabilityResult = LocationAvailability.ready;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);

      expect(gps.isListening, isTrue);
      expect(byKey('nav_waiting'), findsOneWidget);
    });

    testWidgets('a GPS error offers to try again', (tester) async {
      final gps = FakeLocationService();
      await pumpNavigation(tester, location: gps);
      gps.emit(_fix());
      await settle(tester);

      gps.emitError(Exception('GPS broke'));
      await settle(tester);

      expect(textOf(tester, 'nav_problem'), "Couldn't get your position.");
      expect(gps.isListening, isFalse);

      await tester.tap(action);
      await settle(tester);

      expect(gps.isListening, isTrue);
      expect(byKey('nav_problem'), findsNothing);
    });
  });

  testWidgets('leaving the screen switches off the GPS and the compass', (
    tester,
  ) async {
    final gps = FakeLocationService();
    final compass = FakeCompassService();
    await pumpNavigation(tester, location: gps, compass: compass);
    expect(gps.isListening, isTrue);
    expect(compass.isListening, isTrue);

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // the page transition

    expect(find.byType(NavigationScreen), findsNothing);
    expect(gps.isListening, isFalse);
    expect(compass.isListening, isFalse);
  });
}
