import 'dart:async';

import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/models/camera_location.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/data/models/device_status.dart';
import 'package:camera_trap_app/data/models/wifi_access.dart';

/// Simulated cameras for development and tests: no Bluetooth needed.
///
/// Run the app with `--dart-define=FAKE_CAMERAS=true` to use it.
class FakeCameraService implements CameraService {
  FakeCameraService({
    this.delay = const Duration(milliseconds: 1000),
    this.statusInterval = const Duration(seconds: 2),
    this.pingDelay = const Duration(milliseconds: 200),
    this.failSearch = false,
    this.failConnect = false,
    this.failApply = false,
    this.failWifi = false,
    this.unreachable = const {},
    this.lastEvent,
    this.status = const DeviceStatus(batteryPercent: 67, sdFreeGb: 0.67),
    this.config = CameraConfig.defaults,
  });

  /// How long searching and connecting take.
  final Duration delay;
  final Duration statusInterval;
  final Duration pingDelay;

  /// [search] fails, as when Bluetooth is off.
  final bool failSearch;
  final bool failConnect;
  final bool failApply;

  /// `enableWifi` is refused, as when the hotspot can't start.
  final bool failWifi;

  /// Cameras [search] never finds, as if asleep.
  final Set<String> unreachable;

  /// The detection a camera reports from before the connection.
  final CameraEvent? lastEvent;

  /// What a camera reports when connected; the battery then drops 1% per
  /// [statusInterval].
  final DeviceStatus status;
  final CameraConfig config;

  /// Every connection opened, newest last, so tests can drive them.
  final connections = <FakeCameraConnection>[];

  /// What every fake camera's `enableWifi` returns: the firmware's hotspot.
  static final wifi = WifiAccess(
    mode: WifiMode.accessPoint,
    ssid: 'CamTrap-A1B2',
    password: 'camtrap123',
    ip: '192.168.4.1',
    streamUri: Uri.parse('http://192.168.4.1:81/stream'),
  );

  static List<CameraTrap> sampleCameras() => [
    CameraTrap(
      id: '00:11:22:33:44:01',
      name: 'Camera 1',
      bleMac: '00:11:22:33:44:01',
      status: DeviceStatus(
        batteryPercent: 67,
        sdFreeGb: 0.67,
        lastSeen: DateTime(2026, 11, 24, 18, 30),
      ),
      config: CameraConfig.defaults,
      location: CameraLocation(
        latitude: 51.261529433980485,
        longitude: 22.531564688239595,
        updatedAt: DateTime(2026, 11, 24, 18, 25),
      ),
    ),
    CameraTrap(
      id: '00:11:22:33:44:02',
      name: 'Camera 2',
      bleMac: '00:11:22:33:44:02',
      status: DeviceStatus(
        batteryPercent: 99,
        sdFreeGb: 0.39,
        lastSeen: DateTime(2026, 11, 20, 9, 5),
      ),
      location: CameraLocation(
        latitude: 50.0612,
        longitude: 19.9205,
        updatedAt: DateTime(2026, 11, 20, 9),
      ),
    ),
    CameraTrap(
      id: '00:11:22:33:44:03',
      name: 'Camera 3',
      bleMac: '00:11:22:33:44:03',
    ),
  ];

  @override
  Stream<void> search(
    String cameraId, {
    Duration timeout = const Duration(minutes: 6),
  }) async* {
    await Future<void>.delayed(delay);
    if (failSearch) throw Exception('Bluetooth is off');
    if (!unreachable.contains(cameraId)) yield null;
  }

  @override
  Future<CameraConnection> connect(String cameraId) async {
    await Future<void>.delayed(delay);
    if (failConnect) throw Exception('connect failed');
    final connection = FakeCameraConnection(this, cameraId);
    connections.add(connection);
    return connection;
  }
}

class FakeCameraConnection implements CameraConnection {
  FakeCameraConnection(this._service, this.cameraId)
    : _config = _service.config,
      _lastEvent = _service.lastEvent,
      _lastStatus = _service.status.copyWith(
        isOnline: true,
        lastSeen: DateTime.now(),
      ) {
    _ticker = Timer.periodic(_service.statusInterval, (_) => _tick());
  }

  final FakeCameraService _service;
  @override
  final String cameraId;

  CameraConfig _config;
  DeviceStatus _lastStatus;
  CameraEvent? _lastEvent;
  late final Timer _ticker;
  Timer? _detection;
  bool closed = false;

  /// Commands that change the camera, in order, e.g. `SLEEP`.
  final commands = <String>[];

  final _status = StreamController<DeviceStatus>.broadcast();
  final _events = StreamController<CameraEvent>.broadcast();
  final _lost = Completer<void>();

  @override
  DeviceStatus? get lastStatus => _lastStatus;

  @override
  Stream<DeviceStatus> get status => _status.stream;

  @override
  Stream<CameraEvent> get events => _events.stream;

  @override
  Future<void> get lost => _lost.future;

  void _tick() {
    final battery = _lastStatus.batteryPercent;
    _lastStatus = _lastStatus.copyWith(
      batteryPercent: battery == null || battery == 0 ? battery : battery - 1,
      lastSeen: DateTime.now(),
    );
    _status.add(_lastStatus);
  }

  /// Simulates the camera going out of range.
  Future<void> loseConnection() async {
    if (!_lost.isCompleted) _lost.complete();
    await _stop();
  }

  /// Simulates a detection the camera reports by itself.
  void detect(CameraEvent event) {
    _lastEvent = event;
    _events.add(event);
  }

  void _checkOpen() {
    if (closed) throw const CameraDisconnectedException();
  }

  @override
  Future<Duration> ping() async {
    _checkOpen();
    final stopwatch = Stopwatch()..start();
    await Future<void>.delayed(_service.pingDelay);
    return stopwatch.elapsed;
  }

  @override
  Future<CameraConfig> readConfig() async {
    _checkOpen();
    return _config;
  }

  @override
  Future<CameraConfig> applyConfig(CameraConfig config) async {
    _checkOpen();
    await Future<void>.delayed(_service.delay);
    if (_service.failApply) {
      throw const CameraCommandException(CameraCommand.setConfig, 'refused');
    }
    return _config = config;
  }

  @override
  Future<CameraEvent?> lastEvent() async {
    _checkOpen();
    return _lastEvent;
  }

  /// The detection result arrives after [FakeCameraService.delay].
  @override
  Future<void> trigger() async {
    _checkOpen();
    commands.add(CameraCommand.trigger);
    _detection?.cancel();
    _detection = Timer(_service.delay, () {
      detect(
        CameraEvent(
          id: (_lastEvent?.id ?? 0) + 1,
          isAnimal: true,
          scorePercent: 87,
          className: 'fox',
          hits: 2,
          framesChecked: 3,
          framesRecorded: 40,
          duration: const Duration(seconds: 10),
          time: DateTime.now().toUtc(),
        ),
      );
    });
  }

  @override
  Future<void> sleep() async {
    _checkOpen();
    commands.add(CameraCommand.sleep);
    await close();
  }

  @override
  Future<void> reboot() async {
    _checkOpen();
    commands.add(CameraCommand.reboot);
    await close();
  }

  @override
  Future<WifiAccess> enableWifi() async {
    _checkOpen();
    commands.add(CameraCommand.enableWifi);
    await Future<void>.delayed(_service.delay);
    if (_service.failWifi) {
      throw const CameraCommandException(
        CameraCommand.enableWifi,
        'softAP start failed',
      );
    }
    _setWifi(true);
    return FakeCameraService.wifi;
  }

  @override
  Future<void> disableWifi() async {
    _checkOpen();
    commands.add(CameraCommand.disableWifi);
    _setWifi(false);
  }

  @override
  Future<WifiAccess?> wifiInfo() async {
    _checkOpen();
    return _lastStatus.wifiOn ? FakeCameraService.wifi : null;
  }

  /// Like the firmware, which sends a status after Wi-Fi changes.
  void _setWifi(bool on) {
    _lastStatus = _lastStatus.copyWith(wifiOn: on, lastSeen: DateTime.now());
    _status.add(_lastStatus);
  }

  @override
  Future<void> close() => _stop();

  Future<void> _stop() async {
    if (closed) return;
    closed = true;
    _ticker.cancel();
    _detection?.cancel();
    await _status.close();
    await _events.close();
  }
}
