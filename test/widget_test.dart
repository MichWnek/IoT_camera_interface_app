import 'package:camera_trap_app/app.dart';
import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/settings_repository.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/dashboard/widgets/camera_card.dart';
import 'package:camera_trap_app/features/navigation/view/navigation_screen.dart';
import 'package:camera_trap_app/features/nearby/view/nearby_devices_screen.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_stream_client.dart';
import 'package:camera_trap_app/data/fake/fake_compass_service.dart';
import 'package:camera_trap_app/data/fake/fake_location_service.dart';
import 'package:camera_trap_app/data/stream/wifi_network.dart';

import 'fakes/fake_ble_adapter.dart';

class _FailingRepository extends InMemoryCameraRepository {
  _FailingRepository() : super(FakeCameraService.sampleCameras());

  bool fail = true;

  @override
  Future<List<CameraTrap>> loadCameras() async {
    if (fail) throw Exception('load failed');
    return super.loadCameras();
  }
}

CameraTrapApp testApp({
  CameraRepository? repository,
  FakeCameraService? service,
  FakeBleAdapter? adapter,
}) => CameraTrapApp(
  cameraService: service ?? FakeCameraService(delay: Duration.zero),
  cameraRepository:
      repository ?? InMemoryCameraRepository(FakeCameraService.sampleCameras()),
  settingsRepository: InMemorySettingsRepository(),
  bleAdapter: adapter ?? FakeBleAdapter(),
  streamClient: FakeCameraStreamClient(),
  wifiNetwork: const NoopWifiNetwork(),
  locationService: FakeLocationService(),
  compassService: FakeCompassService(),
);

final samples = FakeCameraService.sampleCameras();

/// Something inside the card of camera [id], found by its [key].
Finder inCard(String id, String key) => find.descendant(
  of: find.byKey(ValueKey(id)),
  matching: find.byKey(Key(key)),
);

String? cardText(WidgetTester tester, String id, String key) =>
    tester.widget<Text>(inCard(id, key)).data;

void main() {
  testWidgets('Dashboard shows a spinner, then the saved cameras', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());

    expect(find.text('Camera Traps'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(CameraCard), findsNWidgets(3));
  });

  testWidgets('Dashboard shows an error and Retry when loading fails', (
    WidgetTester tester,
  ) async {
    final repository = _FailingRepository();
    await tester.pumpWidget(testApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.byType(CameraCard), findsNothing);
    expect(find.text("Couldn't load cameras"), findsOneWidget);

    repository.fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.byType(CameraCard), findsNWidgets(3));
  });

  testWidgets('Dashboard shows the last known status of sleeping cameras', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    expect(find.text('Battery: 67%'), findsOneWidget);
    expect(find.textContaining('Last seen'), findsNWidgets(2));
    expect(
      find.text('No status available, connect to device to retrieve status'),
      findsOneWidget,
      reason: 'Camera 3 never connected',
    );
  });

  testWidgets('Tapping a camera connects to it; it stays connected after '
      'leaving, with its live status on the dashboard', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();
    expect(cardText(tester, samples[0].id, 'card_connection'), 'Not connected');

    await tester.tap(find.text('Camera 1'));
    await tester.pumpAndSettle();
    expect(find.byType(ConfigurationScreen), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Battery: 66%'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(ConfigurationScreen), findsNothing);
    expect(find.byType(AlertDialog), findsNothing, reason: 'no questions');
    expect(find.text('Battery: 66%'), findsOneWidget, reason: 'live status');
    expect(
      cardText(tester, samples[0].id, 'card_connection'),
      'Connected',
      reason: 'still connected',
    );

    await tester.pump(const Duration(seconds: 2));
    expect(
      find.text('Battery: 65%'),
      findsOneWidget,
      reason: 'updates keep coming on the dashboard',
    );
  });

  testWidgets('+ opens the nearby camera search', (tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add camera'));
    // Not pumpAndSettle: the scan's progress bar animates for minutes.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // page transition

    expect(find.byType(NearbyDevicesScreen), findsOneWidget);
  });

  group('dashboard cards', () {
    final one = samples[0]; // has a location
    final two = samples[1];
    final three = samples[2]; // no location

    /// Not pumpAndSettle where a search is running: its progress bar never
    /// stops.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('show where each camera is', (tester) async {
      await tester.pumpWidget(testApp());
      await tester.pumpAndSettle();

      expect(
        cardText(tester, one.id, 'card_location'),
        '51.26153, 22.53156 · stored Nov 24',
      );
      expect(
        cardText(tester, three.id, 'card_location'),
        'Location not stored',
      );
    });

    testWidgets('a camera with a location can be navigated to, without '
        'connecting to it', (tester) async {
      await tester.pumpWidget(testApp());
      await tester.pumpAndSettle();

      expect(inCard(one.id, 'card_navigate_button'), findsOneWidget);
      expect(inCard(two.id, 'card_navigate_button'), findsOneWidget);
      expect(inCard(three.id, 'card_navigate_button'), findsNothing);

      await tester.tap(inCard(two.id, 'card_navigate_button'));
      // Not pumpAndSettle: "Waiting for GPS…" spins until a fix.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(NavigationScreen), findsOneWidget);
      expect(find.byType(ConfigurationScreen), findsNothing);
      expect(
        find.descendant(
          of: find.byType(NavigationScreen),
          matching: find.text('Camera 2'),
        ),
        findsOneWidget,
        reason: 'the title',
      );

      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(cardText(tester, two.id, 'card_connection'), 'Not connected');
    });

    testWidgets('Connect connects from the dashboard, without opening the '
        'camera', (tester) async {
      final service = FakeCameraService(delay: Duration.zero);
      await tester.pumpWidget(testApp(service: service));
      await tester.pumpAndSettle();

      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);

      expect(find.byType(ConfigurationScreen), findsNothing);
      expect(cardText(tester, one.id, 'card_connection'), 'Connected');
      expect(inCard(one.id, 'card_sleep_button'), findsOneWidget);
      expect(inCard(one.id, 'card_disconnect_button'), findsOneWidget);
      expect(service.connections.single.cameraId, one.id);
      expect(find.text('Battery: 67%'), findsOneWidget, reason: 'live status');
    });

    testWidgets('opening a camera connected from the dashboard keeps the '
        'connection', (tester) async {
      final service = FakeCameraService(delay: Duration.zero);
      await tester.pumpWidget(testApp(service: service));
      await tester.pumpAndSettle();
      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);

      await tester.tap(find.text(one.name));
      await tester.pumpAndSettle();

      expect(find.byType(ConfigurationScreen), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(service.connections, hasLength(1));
    });

    testWidgets('connecting another camera ends the first connection', (
      tester,
    ) async {
      final service = FakeCameraService(delay: Duration.zero);
      await tester.pumpWidget(testApp(service: service));
      await tester.pumpAndSettle();
      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);

      await tester.tap(inCard(two.id, 'card_connect_button'));
      await settle(tester);

      expect(cardText(tester, one.id, 'card_connection'), 'Not connected');
      expect(cardText(tester, two.id, 'card_connection'), 'Connected');
      expect(service.connections.first.closed, isTrue);
      expect(service.connections.last.cameraId, two.id);
    });

    testWidgets('Disconnect ends the connection', (tester) async {
      final service = FakeCameraService(delay: Duration.zero);
      await tester.pumpWidget(testApp(service: service));
      await tester.pumpAndSettle();
      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);

      await tester.tap(inCard(one.id, 'card_disconnect_button'));
      await settle(tester);

      expect(cardText(tester, one.id, 'card_connection'), 'Not connected');
      expect(service.connections.single.closed, isTrue);
      expect(service.connections.single.commands, isEmpty);
    });

    testWidgets('Sleep puts the camera to sleep and says so', (tester) async {
      final service = FakeCameraService(delay: Duration.zero);
      await tester.pumpWidget(testApp(service: service));
      await tester.pumpAndSettle();
      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);

      await tester.tap(inCard(one.id, 'card_sleep_button'));
      await settle(tester);

      expect(service.connections.single.commands, ['SLEEP']);
      expect(
        cardText(tester, one.id, 'card_connection'),
        'The camera went to sleep.',
      );
      expect(inCard(one.id, 'card_connect_button'), findsOneWidget);
    });

    testWidgets('while looking for the camera, Cancel stops', (tester) async {
      // Searching takes 5 s.
      final service = FakeCameraService(delay: const Duration(seconds: 5));
      await tester.pumpWidget(testApp(service: service));
      await tester.pumpAndSettle();

      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);
      expect(
        cardText(tester, one.id, 'card_connection'),
        startsWith('Looking for the camera'),
      );

      await tester.tap(inCard(one.id, 'card_cancel_button'));
      await settle(tester);

      expect(cardText(tester, one.id, 'card_connection'), 'Not connected');
      await tester.pump(const Duration(seconds: 6)); // the search's own timer
      expect(service.connections, isEmpty, reason: 'it never connected');
      expect(cardText(tester, one.id, 'card_connection'), 'Not connected');
    });

    testWidgets('with Bluetooth off, says so, then connects once it is on', (
      tester,
    ) async {
      final adapter = FakeBleAdapter(availability: BleAvailability.off);
      final service = FakeCameraService(delay: Duration.zero);
      await tester.pumpWidget(testApp(service: service, adapter: adapter));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bluetooth_banner')), findsNothing);

      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);

      expect(find.text('Bluetooth is off.'), findsOneWidget);
      expect(service.connections, isEmpty);

      adapter.changeAvailability(BleAvailability.ready);
      await settle(tester);

      expect(find.byKey(const Key('bluetooth_banner')), findsNothing);
      expect(cardText(tester, one.id, 'card_connection'), 'Connected');
      expect(service.connections.single.cameraId, one.id);
    });

    testWidgets('cancelling the Bluetooth banner forgets the connect', (
      tester,
    ) async {
      final adapter = FakeBleAdapter(availability: BleAvailability.off);
      final service = FakeCameraService(delay: Duration.zero);
      await tester.pumpWidget(testApp(service: service, adapter: adapter));
      await tester.pumpAndSettle();
      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('bluetooth_banner')),
          matching: find.text('Cancel'),
        ),
      );
      await settle(tester);
      adapter.changeAvailability(BleAvailability.ready);
      await settle(tester);

      expect(find.byKey(const Key('bluetooth_banner')), findsNothing);
      expect(service.connections, isEmpty);
    });

    testWidgets('fit a narrow phone in every connection state', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = FakeCameraService(delay: const Duration(seconds: 1));
      await tester.pumpWidget(testApp(service: service));
      await tester.pumpAndSettle();

      // Overflowing rows would fail the test with a layout error.
      await tester.tap(inCard(one.id, 'card_connect_button'));
      await settle(tester); // looking for the camera
      await tester.pump(const Duration(seconds: 3));
      expect(cardText(tester, one.id, 'card_connection'), 'Connected');
      await service.connections.single.loseConnection();
      await settle(tester);
      expect(
        cardText(tester, one.id, 'card_connection'),
        CameraSessionCubit.lostMessage,
      );
    });
  });
}
