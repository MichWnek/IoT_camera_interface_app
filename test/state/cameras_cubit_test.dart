import 'package:bloc_test/bloc_test.dart';
import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records saves, and can fail on demand.
class _Repository extends InMemoryCameraRepository {
  _Repository(super.cameras);

  bool failLoad = false;
  bool failSave = false;
  final saved = <CameraTrap>[];

  @override
  Future<List<CameraTrap>> loadCameras() async {
    if (failLoad) throw Exception('load failed');
    return super.loadCameras();
  }

  @override
  Future<void> saveCamera(CameraTrap camera) async {
    if (failSave) throw Exception('save failed');
    saved.add(camera);
    await super.saveCamera(camera);
  }
}

void main() {
  const online = DeviceStatus(batteryPercent: 50, isOnline: true);
  const newer = DeviceStatus(batteryPercent: 49, isOnline: true);

  late CameraTrap one;
  late CameraTrap two;
  late _Repository repository;

  setUp(() {
    one = CameraTrap(id: '1', name: 'One', bleMac: 'AA', status: online);
    two = CameraTrap(id: '2', name: 'Two', bleMac: 'BB');
    repository = _Repository([one, two]);
  });

  Future<CamerasCubit> loaded() async {
    final cubit = CamerasCubit(repository);
    await cubit.load();
    return cubit;
  }

  CamerasLoaded stateOf(CamerasCubit cubit) => cubit.state as CamerasLoaded;

  test('starts in the loading state', () {
    expect(CamerasCubit(repository).state, const CamerasLoading());
  });

  blocTest<CamerasCubit, CamerasState>(
    'load emits loading, then the cameras, all marked offline',
    build: () => CamerasCubit(repository),
    act: (cubit) => cubit.load(),
    expect: () => [
      const CamerasLoading(),
      CamerasLoaded([
        one.copyWith(status: online.copyWith(isOnline: false)),
        two,
      ]),
    ],
  );

  blocTest<CamerasCubit, CamerasState>(
    'load emits an error when the repository fails',
    build: () => CamerasCubit(repository..failLoad = true),
    act: (cubit) => cubit.load(),
    expect: () => [
      const CamerasLoading(),
      const CamerasError("Couldn't load cameras"),
    ],
  );

  blocTest<CamerasCubit, CamerasState>(
    'retrying after an error loads the cameras',
    build: () => CamerasCubit(repository..failLoad = true),
    act: (cubit) async {
      await cubit.load();
      repository.failLoad = false;
      await cubit.load();
    },
    skip: 3, // loading, error, loading
    expect: () => [isA<CamerasLoaded>()],
  );

  test('addCamera adds and saves a new camera', () async {
    final cubit = await loaded();
    final three = CameraTrap(id: '3', name: 'Three', bleMac: 'CC');

    await cubit.addCamera(three);

    expect(stateOf(cubit).cameras.map((c) => c.id), ['1', '2', '3']);
    expect(repository.saved, [three]);
    expect(cubit.isSaved('3'), isTrue);
  });

  test('addCamera replaces a camera with the same id, in place', () async {
    final cubit = await loaded();

    await cubit.addCamera(one.copyWith(name: 'Renamed'));

    expect(stateOf(cubit).cameras.map((c) => c.name), ['Renamed', 'Two']);
  });

  test('recordStatus updates only that camera, and saves it', () async {
    final cubit = await loaded();

    await cubit.recordStatus('1', newer);

    expect(stateOf(cubit).byId('1')!.status, newer);
    expect(stateOf(cubit).byId('2')!.status, isNull);
    expect(repository.saved.single.status, newer);
  });

  test('recordConfig keeps the configuration as last known', () async {
    final cubit = await loaded();
    final config = CameraConfig.defaults.copyWith(recordSeconds: 30);

    await cubit.recordConfig('2', config);

    expect(stateOf(cubit).byId('2')!.config, config);
  });

  test('recordLocation stores the location, and saves it', () async {
    final cubit = await loaded();
    const location = CameraLocation(latitude: 50.06, longitude: 19.94);

    await cubit.recordLocation('2', location);

    expect(stateOf(cubit).byId('2')!.location, location);
    expect(stateOf(cubit).byId('1')!.location, isNull);
    expect(repository.saved.single.location, location);
  });

  test('recordLocation replaces an earlier location', () async {
    final cubit = await loaded();
    const first = CameraLocation(latitude: 50.06, longitude: 19.94);
    const second = CameraLocation(latitude: 50.07, longitude: 19.95);
    await cubit.recordLocation('2', first);

    await cubit.recordLocation('2', second);

    expect(stateOf(cubit).byId('2')!.location, second);
    expect(repository.saved.last.location, second);
  });

  test('recordLocation ignores cameras that are not saved', () async {
    final cubit = await loaded();
    final before = cubit.state;

    await cubit.recordLocation(
      'unknown',
      const CameraLocation(latitude: 50, longitude: 19),
    );

    expect(cubit.state, before);
    expect(repository.saved, isEmpty);
  });

  test('cameras that are not saved are ignored', () async {
    final cubit = await loaded();
    final before = cubit.state;

    await cubit.recordStatus('unknown', newer);

    expect(cubit.state, before);
    expect(repository.saved, isEmpty);
  });

  test('markOffline keeps the status as last known', () async {
    final cubit = await loaded();
    await cubit.recordStatus('1', newer);

    await cubit.markOffline('1');

    final status = stateOf(cubit).byId('1')!.status!;
    expect(status.isOnline, isFalse);
    expect(status.batteryPercent, 49);
  });

  test('a failed save still shows the change', () async {
    final cubit = await loaded();
    repository.failSave = true;

    await cubit.recordStatus('1', newer);

    expect(stateOf(cubit).byId('1')!.status, newer);
  });
}
