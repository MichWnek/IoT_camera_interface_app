import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_stream_client.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/wifi_network.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/configuration/widgets/config_panel.dart';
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
}) async {
  // Tall enough that the whole screen is built: ListView only builds what
  // is visible, and the buttons are at the bottom.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final cameras = CamerasCubit(
    InMemoryCameraRepository(FakeCameraService.sampleCameras()),
  );
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<CameraService>.value(
          value:
              service ??
              FakeCameraService(delay: Duration.zero, config: _cameraConfig),
        ),
        RepositoryProvider<CameraStreamClient>.value(
          value: streamClient ?? FakeCameraStreamClient(),
        ),
        RepositoryProvider<WifiNetwork>.value(
          value: wifiNetwork ?? FakeWifiNetwork(),
        ),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider.value(value: cameras..load()),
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

  group('leaving', () {
    testWidgets('while connected, offers to put the camera to sleep', (
      tester,
    ) async {
      final service = FakeCameraService(delay: Duration.zero);
      await pumpConfigurationScreen(tester, service: service);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Put the camera to sleep?'), findsOneWidget);

      await tester.tap(find.byKey(const Key('sleep_and_leave_button')));
      await tester.pumpAndSettle();

      expect(find.byType(ConfigurationScreen), findsNothing);
      expect(service.connections.single.commands, ['SLEEP']);
    });

    testWidgets('"Leave awake" leaves without sleeping, but disconnects', (
      tester,
    ) async {
      final service = FakeCameraService(delay: Duration.zero);
      await pumpConfigurationScreen(tester, service: service);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('leave_awake_button')));
      await tester.pumpAndSettle();

      expect(find.byType(ConfigurationScreen), findsNothing);
      expect(service.connections.single.commands, isEmpty);
      expect(service.connections.single.closed, isTrue);
    });

    testWidgets('"Leave awake" with the live view open turns Wi-Fi off first', (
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

      await tester.pageBack();
      await pumpFor(tester, const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('leave_awake_button')));
      await pumpFor(tester, const Duration(seconds: 1));

      expect(find.byType(ConfigurationScreen), findsNothing);
      expect(service.connections.single.commands, [
        'ENABLE_WIFI',
        'DISABLE_WIFI',
      ]);
      expect(service.connections.single.closed, isTrue);
      expect(client.openStreams, 0);
    });

    testWidgets('dismissing the question stays on the screen', (tester) async {
      await pumpConfigurationScreen(tester);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5)); // outside the dialog
      await tester.pumpAndSettle();

      expect(find.byType(ConfigurationScreen), findsOneWidget);
      expect(phaseText(tester).data, 'Connected');
    });

    testWidgets('while not connected, just leaves', (tester) async {
      await pumpConfigurationScreen(
        tester,
        service: FakeCameraService(
          delay: Duration.zero,
          unreachable: {_savedId},
        ),
      );

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Put the camera to sleep?'), findsNothing);
      expect(find.byType(ConfigurationScreen), findsNothing);
    });
  });
}
