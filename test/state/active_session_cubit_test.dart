import 'package:camera_trap_app/data/camera_repository.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/state/active_session_cubit.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final samples = FakeCameraService.sampleCameras();
  final one = samples[0].id;
  final two = samples[1].id;
  final config = CameraConfig.defaults.copyWith(recordSeconds: 20);

  late FakeCameraService service;
  late CamerasCubit cameras;
  late ActiveSessionCubit active;

  setUp(() async {
    service = FakeCameraService(
      delay: Duration.zero,
      statusInterval: const Duration(hours: 1), // no battery ticks
      config: config,
      // Unlike the sample cameras' saved status, to tell them apart.
      status: const DeviceStatus(batteryPercent: 55),
    );
    cameras = CamerasCubit(InMemoryCameraRepository(samples));
    await cameras.load();
    active = ActiveSessionCubit(service: service, cameras: cameras);
  });

  tearDown(() async {
    await active.close();
    await cameras.close();
  });

  CameraTrap saved(String id) => (cameras.state as CamerasLoaded).byId(id)!;

  /// Lets the session's state changes reach the listener.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// Connects to [id] and checks the dashboard shows it online, so a test
  /// that then expects "offline" can't pass just because it never was.
  Future<void> connectOnline(String id) async {
    await active.connect(id);
    await settle();
    expect(saved(id).status?.isOnline, isTrue, reason: 'online first');
  }

  test('starts with no active camera', () {
    expect(active.state, isNull);
    expect(active.sessionOf(one), isNull);
  });

  test('open makes a camera active without connecting', () {
    final session = active.open(one);

    expect(active.state, same(session));
    expect(active.sessionOf(one), same(session));
    expect(active.sessionOf(two), isNull);
    expect(session.state.phase, SessionPhase.idle);
  });

  test('opening the active camera again keeps its session', () async {
    final session = active.open(one);
    await session.connect();

    expect(active.open(one), same(session));
    expect(session.state.isConnected, isTrue);
  });

  test('connecting records the status and config as last known', () async {
    await active.connect(one);
    await settle();

    expect(active.state!.state.isConnected, isTrue);
    expect(saved(one).status?.isOnline, isTrue);
    expect(saved(one).status?.batteryPercent, 55);
    expect(saved(one).config, config);
  });

  test('status updates while connected are recorded', () async {
    // The fake camera's battery drops 1% each status interval.
    final ticking = ActiveSessionCubit(
      service: FakeCameraService(
        delay: Duration.zero,
        statusInterval: const Duration(milliseconds: 10),
      ),
      cameras: cameras,
    );
    addTearDown(ticking.close);
    await ticking.connect(one);

    await Future<void>.delayed(const Duration(milliseconds: 35));

    expect(saved(one).status!.batteryPercent, lessThan(67));
  });

  test('opening another camera ends the first connection', () async {
    await connectOnline(one);
    final first = active.state!;

    final second = active.open(two);
    await settle();

    expect(active.state, same(second));
    expect(first.isClosed, isTrue);
    expect(service.connections.single.closed, isTrue);
    expect(saved(one).status?.isOnline, isFalse, reason: 'marked offline');
    expect(saved(one).status?.batteryPercent, 55, reason: 'kept as last');
  });

  test('disconnect ends the connection; no camera is active', () async {
    await connectOnline(one);
    final session = active.state!;

    await active.disconnect();

    expect(active.state, isNull);
    expect(session.isClosed, isTrue);
    expect(service.connections.single.closed, isTrue);
    expect(saved(one).status?.isOnline, isFalse);
  });

  test('a lost connection marks the camera offline, session stays', () async {
    await connectOnline(one);
    final session = active.state!;

    await service.connections.single.loseConnection();
    await settle();

    expect(active.state, same(session));
    expect(session.state.phase, SessionPhase.failed);
    expect(saved(one).status?.isOnline, isFalse);
  });

  test('closing ends the active connection', () async {
    await connectOnline(one);

    await active.close();

    expect(service.connections.single.closed, isTrue);
    expect(saved(one).status?.isOnline, isFalse);
  });
}
