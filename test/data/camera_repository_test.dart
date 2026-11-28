import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final one = CameraTrap(id: '1', name: 'One', bleMac: '1');
  final two = CameraTrap(id: '2', name: 'Two', bleMac: '2');

  test('saving adds new cameras and replaces one with the same id', () async {
    final repository = InMemoryCameraRepository([one]);

    await repository.saveCamera(two);
    await repository.saveCamera(one.copyWith(name: 'Renamed'));

    expect((await repository.loadCameras()).map((c) => c.name), [
      'Renamed',
      'Two',
    ]);
  });

  test('deleting removes the camera', () async {
    final repository = InMemoryCameraRepository([one, two]);

    await repository.deleteCamera('1');

    expect(await repository.loadCameras(), [two]);
  });

  test('the list it starts with is copied, not changed', () async {
    final start = [one];
    final repository = InMemoryCameraRepository(start);

    await repository.saveCamera(two);

    expect(start, [one]);
  });
}
