import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_stream_client.dart';
import 'package:camera_trap_app/data/fake/fake_compass_service.dart';
import 'package:camera_trap_app/data/fake/fake_location_service.dart';
import 'package:camera_trap_app/data/location/compass_service.dart';
import 'package:camera_trap_app/data/location/location_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/wifi_network.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/configuration/widgets/config_panel.dart';
import 'package:camera_trap_app/features/navigation/store_location_flow.dart';
import 'package:camera_trap_app/features/navigation/view/navigation_screen.dart';
import 'package:camera_trap_app/state/active_session_cubit.dart';
import 'package:camera_trap_app/state/bluetooth_cubit.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_ble_adapter.dart';
import '../../fakes/fake_wifi_network.dart';

final _savedId = FakeCameraService.sampleCameras().first.id; // "Camera 1"

/// The camera's own configuration, different from the defaults so a test
/// can tell which one is on screen.
final _cameraConfig = CameraConfig.defaults.copyWith(recordSeconds: 20);

/// Shows the configuration screen with the providers the app gives it,
/// opened from a launcher page so going back can be tested, and waits until
/// it has connected (or failed to).
Future<CamerasCubit> pumpConfigurationScreen(
  WidgetTester tester, {
  FakeCameraService? service,
  FakeBleAdapter? adapter,
  String? cameraId,
  String name = 'Camera 1',
  CameraStreamClient? streamClient,
  WifiNetwork? wifiNetwork,
  LocationService? locationService,
}) async {
  // Tall enough that the whole screen is built: ListView only builds what
  // is visible, and the buttons are at the bottom.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final cameras = CamerasCubit(
    InMemoryCameraRepository(FakeCameraService.sampleCameras()),
  );
  final cameraService =
      service ?? FakeCameraService(delay: Duration.zero, config: _cameraConfig);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<CameraService>.value(value: cameraService),
        RepositoryProvider<CameraStreamClient>.value(
          value: streamClient ?? FakeCameraStreamClient(),
        ),
        RepositoryProvider<WifiNetwork>.value(
          value: wifiNetwork ?? FakeWifiNetwork(),
        ),
        RepositoryProvider<LocationService>.value(
          value: locationService ?? FakeLocationService(),
        ),
        RepositoryProvider<CompassService>.value(value: FakeCompassService()),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider.value(value: cameras..load()),
          BlocProvider(
            create: (_) =>
                ActiveSessionCubit(service: cameraService, cameras: cameras),
          ),
          BlocProvider(
            create: (_) => BluetoothCubit(adapter ?? FakeBleAdapter()),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ConfigurationScreen(
                      cameraId: cameraId ?? _savedId,
                      name: name,
                    ),
                  ),
                ),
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
  await tester.pumpAndSettle();
  return cameras;
}

const _step = Duration(milliseconds: 100);

void main() {
  final applyButton = find.byKey(const Key('apply_button'));
  final resetButton = find.byKey(const Key('reset_button'));
  final testButton = find.byKey(const Key('test_button'));
  final triggerButton = find.byKey(const Key('trigger_button'));
  final aiSlider = find.byKey(const Key('ai_threshold_slider'));
  final framesSlider = find.byKey(const Key('frames_slider'));
  final hitsSlider = find.byKey(const Key('hits_slider'));
  final phase = find.byKey(const Key('session_phase'));

  bool enabled(Finder button) =>
      (button.evaluate().single.widget as ButtonStyleButton).enabled;

  Text phaseText(WidgetTester tester) => tester.widget<Text>(phase);

  bool liveViewEnabled(WidgetTester tester) => tester
      .widget<ExpansionTile>(find.byKey(const Key('live_view_tile')))
      .enabled;

  /// Not pumpAndSettle: the live view's video never stops moving.
  Future<void> pumpFor(WidgetTester tester, Duration duration) async {
    for (var t = Duration.zero; t < duration; t += _step) {
      await tester.pump(_step);
    }
  }

  testWidgets('connects, then shows live status and the camera\'s config', (
    tester,
  ) async {
    await pumpConfigurationScreen(tester);

    expect(find.text('Camera 1'), findsOneWidget);
    expect(phaseText(tester).data, 'Connected');
    expect(find.text('Battery: 67%'), findsOneWidget);
    expect(find.text('Recording length: 20 s'), findsOneWidget);
    expect(find.text('AI Threshold: 60%'), findsOneWidget);
  });

  testWidgets('status updates live while connected', (tester) async {
    await pumpConfigurationScreen(tester);
    expect(find.text('Battery: 67%'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Battery: 66%'), findsOneWidget);
  });

  testWidgets('with Bluetooth off, says so and only connects once it is on', (
    tester,
  ) async {
    final service = FakeCameraService(delay: Duration.zero);
    final adapter = FakeBleAdapter(availability: BleAvailability.off);
    await pumpConfigurationScreen(tester, service: service, adapter: adapter);

    expect(find.text('Turn on Bluetooth'), findsOneWidget);
    expect(service.connections, isEmpty);

    adapter.changeAvailability(BleAvailability.ready);
    await tester.pumpAndSettle();

    expect(phaseText(tester).data, 'Connected');
    expect(service.connections, hasLength(1));
  });

  testWidgets('a camera that is asleep can be looked for again', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(delay: Duration.zero, unreachable: {_savedId}),
    );

    expect(find.textContaining('Camera not found'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('while not connected, shows the last known status and config', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(delay: Duration.zero, unreachable: {_savedId}),
    );

    expect(find.text('Battery: 67%'), findsOneWidget);
    expect(find.textContaining('Last seen'), findsOneWidget);
    expect(find.textContaining('Last read from the camera'), findsOneWidget);
    expect(liveViewEnabled(tester), isFalse);
  });

  testWidgets('Apply & Reset start out disabled', (tester) async {
    await pumpConfigurationScreen(tester);

    expect(enabled(applyButton), isFalse);
    expect(enabled(resetButton), isFalse);
  });

  testWidgets('Apply & Reset become enabled after changing a slider', (
    tester,
  ) async {
    await pumpConfigurationScreen(tester);

    await tester.drag(aiSlider, const Offset(50, 0));
    await tester.pumpAndSettle();

    expect(enabled(applyButton), isTrue);
    expect(enabled(resetButton), isTrue);
  });

  testWidgets('while not connected, Apply stays disabled but Reset works', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(delay: Duration.zero, unreachable: {_savedId}),
    );

    tester.widget<Slider>(aiSlider).onChanged!(0.35);
    await tester.pump();

    expect(enabled(applyButton), isFalse);
    expect(enabled(resetButton), isTrue);

    await tester.tap(resetButton);
    await tester.pump();

    expect(find.text('AI Threshold: 60%'), findsOneWidget);
    expect(enabled(resetButton), isFalse);
  });

  testWidgets('Apply sends the config, confirms it and remembers it', (
    tester,
  ) async {
    final cameras = await pumpConfigurationScreen(tester);

    tester.widget<Slider>(aiSlider).onChanged!(0.35);
    await tester.pump();
    await tester.tap(applyButton);
    await tester.pumpAndSettle();

    expect(find.text('Configuration applied'), findsOneWidget);
    expect(enabled(applyButton), isFalse);
    expect(enabled(resetButton), isFalse);
    final saved = (cameras.state as CamerasLoaded).byId(_savedId)!;
    expect(
      saved.config!.aiThreshold,
      closeTo(0.35, 0.001),
      reason: 'kept as the last known config',
    );
  });

  testWidgets('A refused apply keeps the changes so the user can retry', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(delay: Duration.zero, failApply: true),
    );

    tester.widget<Slider>(aiSlider).onChanged!(0.35);
    await tester.pump();
    await tester.tap(applyButton);
    await tester.pumpAndSettle();

    expect(
      find.text('The camera refused the configuration: refused'),
      findsOneWidget,
    );
    expect(find.text('AI Threshold: 35%'), findsOneWidget);
    expect(enabled(applyButton), isTrue);
  });

  testWidgets('Reset returns to the last applied change', (tester) async {
    await pumpConfigurationScreen(tester);

    tester.widget<Slider>(aiSlider).onChanged!(0.35);
    await tester.pump();
    await tester.tap(applyButton);
    await tester.pumpAndSettle();

    tester.widget<Slider>(aiSlider).onChanged!(0.8);
    await tester.pump();
    await tester.tap(resetButton);
    await tester.pumpAndSettle();

    expect(find.text('AI Threshold: 35%'), findsOneWidget);
  });

  group('the configuration card', () {
    final configTitle = find.text('Configuration');

    testWidgets('starts open', (tester) async {
      await pumpConfigurationScreen(tester);

      expect(aiSlider, findsOneWidget);
      expect(applyButton, findsOneWidget);
    });

    testWidgets('closed, shows a summary of the configuration', (tester) async {
      await pumpConfigurationScreen(tester);

      await tester.tap(configTitle);
      await tester.pumpAndSettle();

      expect(aiSlider, findsNothing);
      expect(applyButton, findsNothing);
      expect(find.text(ConfigPanel.summary(_cameraConfig)), findsOneWidget);
    });

    testWidgets('closing keeps unsaved changes, and says there are some', (
      tester,
    ) async {
      await pumpConfigurationScreen(tester);
      tester.widget<Slider>(aiSlider).onChanged!(0.35);
      await tester.pump();

      await tester.tap(configTitle);
      await tester.pumpAndSettle();

      expect(find.text('Unsaved changes'), findsOneWidget);

      await tester.tap(configTitle);
      await tester.pumpAndSettle();

      expect(find.text('AI Threshold: 35%'), findsOneWidget);
      expect(enabled(applyButton), isTrue);
      expect(enabled(resetButton), isTrue);
    });

    testWidgets('while not connected, says the settings are the camera\'s '
        'last known', (tester) async {
      await pumpConfigurationScreen(
        tester,
        service: FakeCameraService(
          delay: Duration.zero,
          unreachable: {_savedId},
        ),
      );

      await tester.tap(configTitle);
      await tester.pumpAndSettle();

      expect(find.text('The camera’s, as last read'), findsOneWidget);
    });

    testWidgets('has no Test button: it\'s with the device commands', (
      tester,
    ) async {
      await pumpConfigurationScreen(tester);

      expect(
        find.descendant(
          of: find.byKey(const Key('config_tile')),
          matching: testButton,
        ),
        findsNothing,
      );
      expect(testButton, findsOneWidget);
    });
  });

  testWidgets('fewer frames also lowers the animal frames needed', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(
        delay: Duration.zero,
        config: CameraConfig.defaults.copyWith(requiredHits: 3),
      ),
    );
    expect(find.text('Animal frames needed: 3 of 3'), findsOneWidget);

    tester.widget<Slider>(framesSlider).onChanged!(2);
    await tester.pump();
    expect(find.text('Animal frames needed: 2 of 2'), findsOneWidget);

    tester.widget<Slider>(framesSlider).onChanged!(1);
    await tester.pump();
    expect(find.text('Animal frames needed: 1 of 1'), findsOneWidget);
    expect(hitsSlider, findsNothing, reason: 'nothing to choose from 1 to 1');
  });

  testWidgets('Test shows the echo time and is disabled meanwhile', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(
        delay: Duration.zero,
        pingDelay: const Duration(milliseconds: 200),
      ),
    );

    await tester.tap(testButton);
    await tester.pump();
    expect(enabled(testButton), isFalse);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(find.textContaining('Echo in'), findsOneWidget);
    expect(enabled(testButton), isTrue);
  });

  testWidgets('Test reports no response when the ping times out', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(
        delay: Duration.zero,
        pingDelay: const Duration(seconds: 6),
      ),
    );

    await tester.tap(testButton);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();

    expect(find.text('No response from camera'), findsOneWidget);
    // Let the abandoned ping finish so no timer is left pending.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Test detection disables commands until the result arrives', (
    tester,
  ) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(
        delay: const Duration(milliseconds: 300),
        statusInterval: const Duration(hours: 1),
      ),
    );

    await tester.tap(triggerButton);
    await tester.pump();

    expect(find.byKey(const Key('detecting')), findsOneWidget);
    expect(enabled(triggerButton), isFalse);
    expect(enabled(testButton), isFalse);
    expect(liveViewEnabled(tester), isFalse);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.byKey(const Key('detecting')), findsNothing);
    expect(find.textContaining('Animal detected: fox (87%)'), findsWidgets);
    expect(enabled(triggerButton), isTrue);
  });

  testWidgets('the live view opens on the screen and shows the video', (
    tester,
  ) async {
    final service = FakeCameraService(
      delay: Duration.zero,
      statusInterval: const Duration(hours: 1),
    );
    final client = FakeCameraStreamClient();
    await pumpConfigurationScreen(
      tester,
      service: service,
      streamClient: client,
    );

    await tester.tap(find.text('Live view'));
    await pumpFor(tester, const Duration(seconds: 1));

    expect(find.byType(ConfigurationScreen), findsOneWidget);
    expect(find.byKey(const Key('live_video')), findsOneWidget);
    expect(service.connections.last.commands, ['ENABLE_WIFI']);
    expect(client.openStreams, 1);

    await tester.tap(find.text('Live view'));
    await pumpFor(tester, const Duration(seconds: 1));

    expect(find.byKey(const Key('live_video')), findsNothing);
    expect(service.connections.last.commands, ['ENABLE_WIFI', 'DISABLE_WIFI']);
    expect(client.openStreams, 0);
  });

  testWidgets('the last detection is read when connecting, without a '
      'notification', (tester) async {
    await pumpConfigurationScreen(
      tester,
      service: FakeCameraService(
        delay: Duration.zero,
        lastEvent: const CameraEvent(
          id: 3,
          isAnimal: false,
          scorePercent: 30,
          className: 'person',
          hits: 0,
          framesChecked: 3,
          framesRecorded: 0,
          duration: Duration(milliseconds: 500),
        ),
      ),
    );

    expect(
      find.text(
        'Last detection: Motion, but no animal: best guess person (30%)',
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a camera found nearby can be added to my cameras', (
    tester,
  ) async {
    final cameras = await pumpConfigurationScreen(
      tester,
      cameraId: 'AA:BB:CC:00:00:09',
      name: 'CT-0009',
    );
    final addButton = find.byKey(const Key('add_camera_button'));
    expect(addButton, findsOneWidget);

    await tester.tap(addButton);
    await tester.pump();

    expect(cameras.isSaved('AA:BB:CC:00:00:09'), isTrue);
    expect(find.text('Added to your cameras'), findsOneWidget);
    expect(addButton, findsNothing);
  });

  testWidgets('a saved camera has no add button', (tester) async {
    await pumpConfigurationScreen(tester);

    expect(find.byKey(const Key('add_camera_button')), findsNothing);
  });

  group('leaving and coming back', () {
    /// The app-wide connection holder, as the screen sees it.
    ActiveSessionCubit activeOf(WidgetTester tester) =>
        tester.element(find.text('open')).read<ActiveSessionCubit>();

    /// Opens another camera's screen from the launcher page.
    Future<void> openOther(WidgetTester tester, String id, String name) async {
      Navigator.of(tester.element(find.text('open'))).push(
        MaterialPageRoute<void>(
          builder: (_) => ConfigurationScreen(cameraId: id, name: name),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('leaving keeps the connection, without asking anything', (
      tester,
    ) async {
      final service = FakeCameraService(delay: Duration.zero);
      await pumpConfigurationScreen(tester, service: service);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byType(ConfigurationScreen), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(service.connections.single.closed, isFalse);
      expect(service.connections.single.commands, isEmpty);
      expect(activeOf(tester).state?.state.isConnected, isTrue);
    });

    testWidgets('coming back reuses the connection', (tester) async {
      final service = FakeCameraService(
        delay: Duration.zero,
        config: _cameraConfig,
      );
      await pumpConfigurationScreen(tester, service: service);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(phaseText(tester).data, 'Connected');
      expect(service.connections, hasLength(1), reason: 'no new connection');
      expect(
        find.text('Recording length: 20 s'),
        findsOneWidget,
        reason: "the camera's config, from the session",
      );
    });

    testWidgets('leaving with the live view open turns Wi-Fi off, stays '
        'connected', (tester) async {
      final service = FakeCameraService(
        delay: Duration.zero,
        statusInterval: const Duration(hours: 1),
      );
      final client = FakeCameraStreamClient();
      await pumpConfigurationScreen(
        tester,
        service: service,
        streamClient: client,
      );
      await tester.tap(find.text('Live view'));
      await pumpFor(tester, const Duration(seconds: 1));

      await tester.pageBack();
      await pumpFor(tester, const Duration(seconds: 1));

      expect(find.byType(ConfigurationScreen), findsNothing);
      expect(service.connections.single.commands, [
        'ENABLE_WIFI',
        'DISABLE_WIFI',
      ]);
      expect(service.connections.single.closed, isFalse);
      expect(client.openStreams, 0);
    });

    testWidgets('leaving a camera found nearby disconnects it', (tester) async {
      final service = FakeCameraService(delay: Duration.zero);
      await pumpConfigurationScreen(
        tester,
        service: service,
        cameraId: 'AA:BB:CC:00:00:09',
        name: 'CT-0009',
      );

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(service.connections.single.closed, isTrue);
      expect(activeOf(tester).state, isNull);
    });

    testWidgets('a nearby camera added before leaving stays connected', (
      tester,
    ) async {
      final service = FakeCameraService(delay: Duration.zero);
      await pumpConfigurationScreen(
        tester,
        service: service,
        cameraId: 'AA:BB:CC:00:00:09',
        name: 'CT-0009',
      );
      await tester.tap(find.byKey(const Key('add_camera_button')));
      await tester.pump();

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(service.connections.single.closed, isFalse);
    });

    testWidgets("another camera's connection isn't taken over by opening", (
      tester,
    ) async {
      final service = FakeCameraService(delay: Duration.zero);
      await pumpConfigurationScreen(tester, service: service); // Camera 1
      await tester.pageBack();
      await tester.pumpAndSettle();
      final two = FakeCameraService.sampleCameras()[1];

      await openOther(tester, two.id, two.name);

      expect(phaseText(tester).data, 'Not connected');
      expect(
        find.text('Camera 1 is connected. Connecting here disconnects it.'),
        findsOneWidget,
      );
      expect(service.connections, hasLength(1));
      expect(service.connections.single.closed, isFalse);
    });

    testWidgets('Connect takes over from the other camera', (tester) async {
      final service = FakeCameraService(
        delay: Duration.zero,
        config: _cameraConfig,
      );
      final cameras = await pumpConfigurationScreen(tester, service: service);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final two = FakeCameraService.sampleCameras()[1];
      await openOther(tester, two.id, two.name);

      await tester.tap(find.byKey(const Key('connect_button')));
      await tester.pumpAndSettle();

      expect(phaseText(tester).data, 'Connected');
      expect(find.byKey(const Key('connection_notice')), findsNothing);
      expect(service.connections, hasLength(2));
      expect(service.connections.first.closed, isTrue);
      expect(service.connections.last.cameraId, two.id);
      expect(
        find.text('Recording length: 20 s'),
        findsOneWidget,
        reason: "the new camera's config arrived",
      );
      final one = (cameras.state as CamerasLoaded).byId(_savedId)!;
      expect(one.status?.isOnline, isFalse, reason: 'Camera 1 is offline');
    });

    testWidgets('no notice once the other camera is no longer connected', (
      tester,
    ) async {
      final service = FakeCameraService(delay: Duration.zero);
      await pumpConfigurationScreen(tester, service: service);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final two = FakeCameraService.sampleCameras()[1];
      await openOther(tester, two.id, two.name);
      expect(find.byKey(const Key('connection_notice')), findsOneWidget);

      await service.connections.single.loseConnection();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('connection_notice')), findsNothing);
    });
  });

  group('location', () {
    final storeButton = find.byKey(const Key('store_location_button'));
    final camera3 = FakeCameraService.sampleCameras()[2]; // no location
    final confirmStore = find.byKey(const Key('confirm_location_store'));

    GpsFix fix(double accuracy) => GpsFix(
      point: (latitude: 50.07, longitude: 19.93),
      accuracyMeters: accuracy,
      time: DateTime(2026, 11, 29),
    );

    CameraLocation? stored(CamerasCubit cameras, String id) =>
        (cameras.state as CamerasLoaded).byId(id)?.location;

    /// Not pumpAndSettle: the GPS dialog's spinner never stops.
    Future<void> pumpDialog(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<CamerasCubit> openCamera3(
      WidgetTester tester,
      FakeLocationService gps,
    ) => pumpConfigurationScreen(
      tester,
      cameraId: camera3.id,
      name: camera3.name,
      locationService: gps,
    );

    testWidgets('shows the stored location', (tester) async {
      await pumpConfigurationScreen(tester); // Camera 1 has one

      expect(find.text('51.26153, 22.53156'), findsOneWidget);
      expect(find.byKey(const Key('location_stored_at')), findsOneWidget);
      expect(find.text('Update location'), findsOneWidget);
    });

    testWidgets('a camera without a location says so', (tester) async {
      await openCamera3(tester, FakeLocationService());

      expect(find.byKey(const Key('location_missing')), findsOneWidget);
      expect(find.text('Store current location'), findsOneWidget);
      expect(enabled(storeButton), isTrue);
    });

    testWidgets('storing needs a connection to the camera', (tester) async {
      await pumpConfigurationScreen(
        tester,
        service: FakeCameraService(
          delay: Duration.zero,
          unreachable: {_savedId},
        ),
      );

      expect(enabled(storeButton), isFalse);
      expect(
        find.text('Connect to the camera to store its location'),
        findsOneWidget,
      );
    });

    testWidgets('a camera found nearby has to be added first', (tester) async {
      await pumpConfigurationScreen(
        tester,
        cameraId: 'AA:BB:CC:00:00:09',
        name: 'CT-0009',
      );

      expect(enabled(storeButton), isFalse);
      expect(
        find.text('Add the camera to your cameras to store its location'),
        findsOneWidget,
      );
    });

    testWidgets('waits for an accurate fix, confirms, then stores it', (
      tester,
    ) async {
      final gps = FakeLocationService();
      final cameras = await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);
      expect(find.text('Waiting for GPS signal…'), findsOneWidget);

      gps.emit(fix(25));
      await tester.pump();
      expect(find.text('Accuracy so far: ±25 m'), findsOneWidget);

      gps.emit(fix(6));
      await pumpDialog(tester);
      expect(find.byType(GpsFixDialog), findsNothing);
      expect(
        find.text(
          'Are you next to Camera 3? Its location will be set '
          'to where you are now.',
        ),
        findsOneWidget,
      );
      expect(find.text('GPS accuracy: ±6 m'), findsOneWidget);
      expect(find.byKey(const Key('confirm_replaces')), findsNothing);
      expect(find.byKey(const Key('confirm_poor_accuracy')), findsNothing);
      expect(gps.isListening, isFalse, reason: 'the GPS is released');

      await tester.tap(confirmStore);
      await pumpDialog(tester);

      final location = stored(cameras, camera3.id)!;
      expect(location.latitude, 50.07);
      expect(location.longitude, 19.93);
      expect(location.updatedAt, isNotNull);
      expect(find.text('Location stored'), findsOneWidget);
      expect(find.text('50.07000, 19.93000'), findsOneWidget);
    });

    testWidgets('over a stored location, says it will be replaced', (
      tester,
    ) async {
      final gps = FakeLocationService();
      final cameras = await pumpConfigurationScreen(
        tester,
        locationService: gps,
      );
      final before = stored(cameras, _savedId);

      await tester.tap(storeButton);
      await pumpDialog(tester);
      gps.emit(fix(6));
      await pumpDialog(tester);

      expect(find.byKey(const Key('confirm_replaces')), findsOneWidget);
      expect(
        find.textContaining('This replaces the location stored Nov 24'),
        findsOneWidget,
      );
      expect(stored(cameras, _savedId), before, reason: 'not yet');

      await tester.tap(confirmStore);
      await pumpDialog(tester);
      expect(stored(cameras, _savedId)!.latitude, 50.07);
    });

    testWidgets('cancelling the confirmation stores nothing', (tester) async {
      final gps = FakeLocationService();
      final cameras = await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);
      gps.emit(fix(6));
      await pumpDialog(tester);
      await tester.tap(find.byKey(const Key('confirm_location_cancel')));
      await pumpDialog(tester);

      expect(stored(cameras, camera3.id), isNull);
      expect(find.text('Location stored'), findsNothing);
    });

    testWidgets('cancelling the GPS wait stores nothing, releases the GPS', (
      tester,
    ) async {
      final gps = FakeLocationService();
      final cameras = await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);
      expect(gps.isListening, isTrue);
      gps.emit(fix(25));
      await tester.tap(find.byKey(const Key('gps_cancel_button')));
      await pumpDialog(tester);

      expect(find.byType(GpsFixDialog), findsNothing);
      expect(find.byType(ConfirmLocationDialog), findsNothing);
      expect(gps.isListening, isFalse);
      expect(stored(cameras, camera3.id), isNull);
    });

    testWidgets('"Use now" takes a weaker reading, with a warning', (
      tester,
    ) async {
      final gps = FakeLocationService();
      await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);
      final useNow = find.byKey(const Key('gps_use_now_button'));
      expect(tester.widget<TextButton>(useNow).enabled, isFalse);

      gps.emit(fix(45));
      await tester.pump();
      await tester.tap(useNow);
      await pumpDialog(tester);

      expect(find.text('GPS accuracy: ±45 m'), findsOneWidget);
      expect(find.byKey(const Key('confirm_poor_accuracy')), findsOneWidget);
    });

    testWidgets('no GPS signal before the timeout says so', (tester) async {
      final gps = FakeLocationService();
      await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);
      await tester.pump(const Duration(seconds: 21));

      expect(find.byKey(const Key('gps_problem')), findsOneWidget);
      expect(gps.isListening, isFalse);
      await tester.tap(find.byKey(const Key('gps_cancel_button')));
      await pumpDialog(tester);
      expect(find.byType(GpsFixDialog), findsNothing);
    });

    testWidgets('asks for the location permission first', (tester) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.permissionRequired,
        afterRequest: LocationAvailability.ready,
      );
      await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);

      expect(gps.permissionRequests, 1);
      expect(find.byType(GpsFixDialog), findsOneWidget);
    });

    testWidgets('a refused permission is explained, without the dialog', (
      tester,
    ) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.permissionRequired,
      );
      await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);

      expect(gps.permissionRequests, 1);
      expect(find.byType(GpsFixDialog), findsNothing);
      expect(
        find.text('Storing where the camera is needs the location permission.'),
        findsOneWidget,
      );
    });

    testWidgets('only approximate location asks again for precise', (
      tester,
    ) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.approximateOnly,
      );
      await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);

      expect(gps.permissionRequests, 1);
      expect(find.byType(GpsFixDialog), findsNothing);
      await tester.tap(find.text('Settings'));
      expect(gps.openedSettings, [LocationAvailability.approximateOnly]);
    });

    testWidgets('location switched off offers to turn it on', (tester) async {
      final gps = FakeLocationService(
        availabilityResult: LocationAvailability.serviceOff,
      );
      await openCamera3(tester, gps);

      await tester.tap(storeButton);
      await pumpDialog(tester);

      expect(gps.permissionRequests, 0);
      expect(find.byType(GpsFixDialog), findsNothing);
      await tester.tap(find.text('Turn on'));
      expect(gps.openedSettings, [LocationAvailability.serviceOff]);
    });

    testWidgets('after adding a nearby camera, offers to store its location', (
      tester,
    ) async {
      final gps = FakeLocationService();
      final cameras = await pumpConfigurationScreen(
        tester,
        cameraId: 'AA:BB:CC:00:00:09',
        name: 'CT-0009',
        locationService: gps,
      );

      await tester.tap(find.byKey(const Key('add_camera_button')));
      await pumpDialog(tester);
      await tester.tap(find.text('Store location'));
      await pumpDialog(tester);
      gps.emit(fix(6));
      await pumpDialog(tester);
      await tester.tap(confirmStore);
      await pumpDialog(tester);

      expect(stored(cameras, 'AA:BB:CC:00:00:09')?.latitude, 50.07);
    });

    group('navigate button', () {
      final navigateButton = find.byKey(const Key('navigate_button'));
      bool canNavigate(WidgetTester tester) =>
          tester.widget<IconButton>(navigateButton).onPressed != null;

      testWidgets('opens the compass towards a camera with a location', (
        tester,
      ) async {
        await pumpConfigurationScreen(tester); // Camera 1 has one
        expect(canNavigate(tester), isTrue);

        await tester.tap(navigateButton);
        // Not pumpAndSettle: "Waiting for GPS…" spins until a fix.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byType(NavigationScreen), findsOneWidget);
        expect(find.byKey(const Key('nav_waiting')), findsOneWidget);
      });

      testWidgets('is disabled while no location is stored', (tester) async {
        await openCamera3(tester, FakeLocationService());

        expect(canNavigate(tester), isFalse);
      });

      testWidgets('is not shown for a camera not in my cameras', (
        tester,
      ) async {
        await pumpConfigurationScreen(tester, cameraId: 'unsaved', name: 'X');

        expect(find.byKey(const Key('add_camera_button')), findsOneWidget);
        expect(navigateButton, findsNothing);
      });
    });
  });
}
