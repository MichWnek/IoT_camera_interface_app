import 'package:camera_trap_app/data/ble/ble_adapter.dart';
import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/nearby/view/nearby_devices_screen.dart';
import 'package:camera_trap_app/state/active_session_cubit.dart';
import 'package:camera_trap_app/state/bluetooth_cubit.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_ble_adapter.dart';

Future<void> pumpNearby(
  WidgetTester tester,
  FakeBleAdapter adapter, {
  List<CameraTrap> saved = const [],
}) async {
  final service = FakeCameraService(delay: Duration.zero);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<BleAdapter>.value(value: adapter),
        RepositoryProvider<CameraService>.value(value: service),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => BluetoothCubit(adapter)),
          BlocProvider(
            create: (_) =>
                CamerasCubit(InMemoryCameraRepository(saved))..load(),
          ),
          BlocProvider(
            create: (context) => ActiveSessionCubit(
              service: service,
              cameras: context.read<CamerasCubit>(),
            ),
          ),
        ],
        child: const MaterialApp(home: NearbyDevicesScreen()),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  const camera = BleScanResult(id: 'AA:BB', name: 'CT-AB01', rssi: -55);
  const unnamed = BleScanResult(id: 'CC:DD', name: '', rssi: -70);

  testWidgets('Asks for permission when it is missing', (tester) async {
    final adapter = FakeBleAdapter(
      availability: BleAvailability.permissionRequired,
    );
    await pumpNearby(tester, adapter);

    await tester.tap(find.text('Allow Bluetooth'));
    await tester.pump();

    expect(adapter.requestPermissionsCalls, 1);
  });

  testWidgets('Sends the user to settings when permission was refused', (
    tester,
  ) async {
    final adapter = FakeBleAdapter(
      availability: BleAvailability.permissionPermanentlyDenied,
    );
    await pumpNearby(tester, adapter);

    await tester.tap(find.text('Open settings'));
    await tester.pump();

    expect(adapter.openSettingsCalls, 1);
  });

  testWidgets('Offers to turn Bluetooth on when it is off', (tester) async {
    final adapter = FakeBleAdapter(availability: BleAvailability.off);
    await pumpNearby(tester, adapter);

    await tester.tap(find.text('Turn on Bluetooth'));
    await tester.pump();

    expect(adapter.turnOnCalls, 1);
  });

  testWidgets('Where Bluetooth cannot be turned on by the app, explains how', (
    tester,
  ) async {
    final adapter = FakeBleAdapter(
      availability: BleAvailability.off,
      canTurnOn: false,
    );
    await pumpNearby(tester, adapter);

    expect(find.text('Turn on Bluetooth'), findsNothing);
    expect(find.textContaining('Control Center'), findsOneWidget);
  });

  testWidgets('Scans for camera traps only, for long enough to catch a '
      'sleeping one', (tester) async {
    final adapter = FakeBleAdapter();
    await pumpNearby(tester, adapter);

    expect(adapter.scanCalls, 1);
    expect(adapter.lastScanServices, [CameraProtocol.serviceUuid]);
    expect(find.textContaining('Wave in front'), findsOneWidget);
  });

  testWidgets('Lists cameras with their signal; unnamed ones too', (
    tester,
  ) async {
    final adapter = FakeBleAdapter();
    await pumpNearby(tester, adapter);

    adapter.scanController.add([camera, unnamed]);
    await tester.pump();

    expect(find.text('CT-AB01'), findsOneWidget);
    expect(find.text('-55 dBm'), findsOneWidget);
    expect(find.text('Camera trap'), findsOneWidget, reason: 'unnamed');
  });

  testWidgets('Marks cameras that are already saved', (tester) async {
    final adapter = FakeBleAdapter();
    await pumpNearby(
      tester,
      adapter,
      saved: [CameraTrap(id: 'AA:BB', name: 'Garden', bleMac: 'AA:BB')],
    );

    adapter.scanController.add([camera]);
    await tester.pump();

    expect(find.text('AA:BB · Saved'), findsOneWidget);
  });

  testWidgets('Starts scanning when Bluetooth is switched on', (tester) async {
    final adapter = FakeBleAdapter(availability: BleAvailability.off);
    await pumpNearby(tester, adapter);
    expect(adapter.scanCalls, 0);

    adapter.changeAvailability(BleAvailability.ready);
    await tester.pump();
    await tester.pump();

    expect(adapter.scanCalls, 1);
  });

  testWidgets('Tapping a camera stops the scan and opens it', (tester) async {
    final adapter = FakeBleAdapter();
    await pumpNearby(tester, adapter);
    adapter.scanController.add([camera]);
    await tester.pump();

    await tester.tap(find.text('CT-AB01'));
    await tester.pumpAndSettle();

    expect(adapter.scanCancelled, isTrue, reason: 'scan stops before connect');
    expect(find.byType(ConfigurationScreen), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
  });
}
