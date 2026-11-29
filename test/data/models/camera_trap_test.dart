import 'package:flutter_test/flutter_test.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';

void main() {
  test('Two CameraTrap objects with same values are equal', () {
    final trap1 = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:55',
      status: null,
    );
    final trap2 = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:55',
      status: null,
    );
    expect(trap1, equals(trap2));
  });

  test('Two CameraTrap objects with different values are not equal', () {
    final trap1 = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:55',
      status: null,
    );
    final trap2 = CameraTrap(
      id: '2',
      name: 'Camera 2',
      bleMac: '66:77:88:99:AA:BB',
      status: null,
    );
    final trap = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:56',
      status: null,
    );
    expect(trap1, isNot(equals(trap2)));
    expect(trap1, isNot(equals(trap)));
  });

  test('CopyWith creates a new CameraTrap with updated values', () {
    final trap1 = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:55',
      status: null,
    );
    final trap2 = trap1.copyWith(name: 'Camera 2');
    expect(trap2.id, equals('1'));
    expect(trap2.name, equals('Camera 2'));
    expect(trap2.bleMac, equals('00:11:22:33:44:55'));
    expect(trap2.status, isNull);
  });

  test('No DeviceStatus required for CameraTrap', () {
    final trap = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:55',
      status: null,
    );
    expect(trap.status, isNull);
  });

  test('ClearStatus returns a new CameraTrap with null status', () {
    final trap1 = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:55',
      status: const DeviceStatus(
        batteryPercent: 50,
        sdFreeGb: 1.0,
        isOnline: true,
      ),
    );
    final trap2 = trap1.clearStatus();
    expect(trap2.status, isNull);
  });

  test('CameraTraps that differ only in location are not equal', () {
    final trap = CameraTrap(id: '1', name: 'Camera 1', bleMac: 'AA');
    final located = trap.copyWith(
      location: const CameraLocation(latitude: 50, longitude: 19),
    );

    expect(located, isNot(equals(trap)));
    expect(
      located,
      equals(
        trap.copyWith(
          location: const CameraLocation(latitude: 50, longitude: 19),
        ),
      ),
    );
  });

  test('ClearStatus keeps the location', () {
    const location = CameraLocation(latitude: 50, longitude: 19);
    final trap = CameraTrap(
      id: '1',
      name: 'Camera 1',
      bleMac: 'AA',
      status: const DeviceStatus(isOnline: true),
      location: location,
    );

    expect(trap.clearStatus().location, location);
  });
}
