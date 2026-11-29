import 'package:camera_trap_app/app.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/settings_repository.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/dashboard/widgets/camera_card.dart';
import 'package:camera_trap_app/features/nearby/view/nearby_devices_screen.dart';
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

CameraTrapApp testApp({CameraRepository? repository}) => CameraTrapApp(
  cameraService: FakeCameraService(delay: Duration.zero),
  cameraRepository:
      repository ?? InMemoryCameraRepository(FakeCameraService.sampleCameras()),
  settingsRepository: InMemorySettingsRepository(),
  bleAdapter: FakeBleAdapter(),
  streamClient: FakeCameraStreamClient(),
  wifiNetwork: const NoopWifiNetwork(),
  locationService: FakeLocationService(),
  compassService: FakeCompassService(),
);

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

  testWidgets('Tapping a camera connects to it; its status is kept after '
      'leaving', (WidgetTester tester) async {
    await tester.pumpWidget(testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Camera 1'));
    await tester.pumpAndSettle();
    expect(find.byType(ConfigurationScreen), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Battery: 66%'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('leave_awake_button')));
    await tester.pumpAndSettle();

    expect(find.byType(ConfigurationScreen), findsNothing);
    // The exact battery depends on how many 2 s ticks passed while the
    // dialog was open; what matters is that it's newer than the saved 67%.
    expect(find.text('Battery: 67%'), findsNothing, reason: 'status kept');
    expect(
      find.byIcon(Icons.bluetooth_connected),
      findsNothing,
      reason: 'no longer shown as connected',
    );
    expect(
      find.textContaining('Last seen'),
      findsNWidgets(2),
      reason: 'Camera 1 now has a last seen time too',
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
}
