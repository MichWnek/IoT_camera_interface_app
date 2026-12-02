import 'dart:async';

import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:camera_trap_app/state/live_view_cubit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fakes/fake_wifi_network.dart';

/// A stream client the test drives by hand: it decides when the camera
/// becomes reachable, and sends pictures, errors and the end itself.
class ControlledStreamClient implements CameraStreamClient {
  ControlledStreamClient({List<String>? log}) : log = log ?? [];

  /// Gets `reachable?` for every [isReachable], to see the order of calls
  /// across fakes.
  final List<String> log;

  /// [isReachable] says no this many times first.
  int unreachableChecks = 0;
  int reachChecks = 0;

  /// The video of the latest [frames] call.
  StreamController<Uint8List>? video;
  int framesCalls = 0;
  int cancels = 0;

  @override
  Future<bool> isReachable(WifiAccess access) async {
    log.add('reachable?');
    return ++reachChecks > unreachableChecks;
  }

  @override
  Stream<Uint8List> frames(WifiAccess access) {
    framesCalls++;
    final video = this.video = StreamController<Uint8List>(
      onCancel: () => cancels++,
    );
    return video.stream;
  }

  void send(int byte) => video!.add(Uint8List.fromList([byte]));
}

/// The camera's Bluetooth side: counts the Wi-Fi commands, and can fail.
class FakeWifiCommands {
  int enables = 0;
  int disables = 0;
  Object? enableError;
  Object? disableError;

  /// When set, `ENABLE_WIFI` waits for it, as if the camera were slow.
  Completer<void>? enableGate;

  /// What happened, in order, to check that disabling came after enabling.
  final log = <String>[];

  Future<WifiAccess> enable() async {
    enables++;
    log.add('enable');
    await enableGate?.future;
    final error = enableError;
    if (error != null) throw error;
    log.add('enabled');
    return FakeCameraService.wifi;
  }

  Future<void> disable() async {
    disables++;
    log.add('disable');
    final error = disableError;
    if (error != null) throw error;
  }
}

void main() {
  final ssid = FakeCameraService.wifi.ssid;

  late ControlledStreamClient client;
  late FakeWifiCommands wifi;
  late FakeWifiNetwork network;

  /// The stream client's and the network's calls, in order.
  late List<String> calls;

  /// Only the network's.
  List<String> networkCalls() =>
      calls.where((call) => call != 'reachable?').toList();

  setUp(() {
    calls = [];
    client = ControlledStreamClient(log: calls);
    wifi = FakeWifiCommands();
    network = FakeWifiNetwork(log: calls);
  });

  LiveViewCubit cubit({Duration networkTimeout = const Duration(seconds: 1)}) =>
      LiveViewCubit(
        enableWifi: wifi.enable,
        disableWifi: wifi.disable,
        client: client,
        network: network,
        pollInterval: const Duration(milliseconds: 10),
        networkTimeout: networkTimeout,
      );

  /// Collects the phases the cubit goes through.
  List<LiveViewPhase> phasesOf(LiveViewCubit cubit) {
    final phases = <LiveViewPhase>[];
    cubit.stream.listen((s) {
      if (phases.isEmpty || phases.last != s.phase) phases.add(s.phase);
    });
    return phases;
  }

  test('starts by turning Wi-Fi on', () {
    expect(cubit().state.phase, LiveViewPhase.enablingWifi);
  });

  test('turns Wi-Fi on, waits for the network, then streams', () async {
    final live = cubit();
    final phases = phasesOf(live);
    final frames = <Uint8List>[];
    live.frames.listen(frames.add);

    await live.start();
    client
      ..send(1)
      ..send(2);
    await pumpEventQueue();

    expect(phases, [
      LiveViewPhase.enablingWifi,
      LiveViewPhase.waitingForNetwork,
      LiveViewPhase.starting,
      LiveViewPhase.streaming,
    ]);
    expect(live.state.access, FakeCameraService.wifi);
    expect(frames, [
      [1],
      [2],
    ]);
    expect(live.lastFrame, [2]);
    await live.close();
  });

  test('stays starting until the first picture arrives', () async {
    final live = cubit();

    await live.start();

    expect(live.state.phase, LiveViewPhase.starting);
    await live.close();
  });

  test('keeps checking until the phone has joined the network', () async {
    client.unreachableChecks = 3;
    final live = cubit();

    await live.start();

    expect(client.reachChecks, 4);
    expect(live.state.phase, LiveViewPhase.starting);
    await live.close();
  });

  group('turning Wi-Fi on fails', () {
    test('with the camera\'s reason when it refuses', () async {
      wifi.enableError = const CameraCommandException(
        CameraCommand.enableWifi,
        'softAP start failed',
      );
      final live = cubit();

      await live.start();

      expect(live.state.phase, LiveViewPhase.failed);
      expect(
        live.state.message,
        LiveViewCubit.wifiRefusedMessage('softAP start failed'),
      );
      expect(live.state.access, isNull);
      await live.close();
    });

    test('saying so when Bluetooth is not connected', () async {
      wifi.enableError = const CameraDisconnectedException();
      final live = cubit();

      await live.start();

      expect(live.state.message, LiveViewCubit.notConnectedMessage);
      await live.close();
    });

    test('saying so when the camera does not answer', () async {
      wifi.enableError = TimeoutException('no reply');
      final live = cubit();

      await live.start();

      expect(live.state.message, LiveViewCubit.noResponseMessage);
      await live.close();
    });

    test('retry turns it on again', () async {
      wifi.enableError = TimeoutException('no reply');
      final live = cubit();
      await live.start();

      wifi.enableError = null;
      await live.retry();

      expect(wifi.enables, 2);
      expect(live.state.phase, LiveViewPhase.starting);
      await live.close();
    });
  });

  group('the phone never joins', () {
    test('gives up, naming the network, and keeps its details', () async {
      client.unreachableChecks = 1000;
      final live = cubit(networkTimeout: const Duration(milliseconds: 50));

      await live.start();

      expect(live.state.phase, LiveViewPhase.failed);
      expect(live.state.message, LiveViewCubit.notReachableMessage(ssid));
      expect(live.state.access, FakeCameraService.wifi);
      await live.close();
    });

    test('retry waits for the network again, without turning Wi-Fi on '
        'again', () async {
      client.unreachableChecks = 1000;
      final live = cubit(networkTimeout: const Duration(milliseconds: 50));
      await live.start();

      client.unreachableChecks = 0;
      await live.retry();

      expect(wifi.enables, 1);
      expect(live.state.phase, LiveViewPhase.starting);
      await live.close();
    });
  });

  group('the video fails', () {
    Future<LiveViewCubit> streaming() async {
      final live = cubit();
      await live.start();
      client.send(1);
      await pumpEventQueue();
      expect(live.state.phase, LiveViewPhase.streaming);
      return live;
    }

    test('503: the camera is not ready', () async {
      final live = cubit();
      await live.start();

      client.video!.addError(const CameraStreamException(503, 'no camera'));
      await pumpEventQueue();

      expect(live.state.phase, LiveViewPhase.failed);
      expect(live.state.message, LiveViewCubit.cameraNotReadyMessage);
      expect(live.state.access, FakeCameraService.wifi);
      await live.close();
    });

    test('other refusals give the code', () async {
      final live = cubit();
      await live.start();

      client.video!.addError(const CameraStreamException(404, ''));
      await pumpEventQueue();

      expect(live.state.message, contains('404'));
      await live.close();
    });

    test('a stall says the video stopped', () async {
      final live = await streaming();

      client.video!.addError(TimeoutException('no picture'));
      await pumpEventQueue();

      expect(live.state.phase, LiveViewPhase.failed);
      expect(live.state.message, LiveViewCubit.videoStoppedMessage(ssid));
      await live.close();
    });

    test('the camera ending the video says it stopped', () async {
      final live = await streaming();

      await client.video!.close();
      await pumpEventQueue();

      expect(live.state.phase, LiveViewPhase.failed);
      expect(live.state.message, LiveViewCubit.videoStoppedMessage(ssid));
      await live.close();
    });

    test('data that is not video says so', () async {
      final live = await streaming();

      client.video!.addError(const FormatException('bad part'));
      await pumpEventQueue();

      expect(live.state.message, LiveViewCubit.notVideoMessage);
      await live.close();
    });

    test('retry opens the video again', () async {
      final live = await streaming();
      client.video!.addError(TimeoutException('no picture'));
      await pumpEventQueue();

      await live.retry();
      client.send(2);
      await pumpEventQueue();

      expect(client.framesCalls, 2);
      expect(live.state.phase, LiveViewPhase.streaming);
      expect(live.lastFrame, [2]);
      await live.close();
    });
  });

  test('retry while streaming hangs up the old video first', () async {
    final live = cubit();
    await live.start();

    await live.retry();

    expect(client.cancels, 1);
    expect(client.framesCalls, 2);
    await live.close();
  });

  group('the camera\'s Wi-Fi as the phone\'s network', () {
    test('is used once Wi-Fi is on, before checking for the camera', () async {
      client.unreachableChecks = 1;
      final live = cubit();

      await live.start();

      expect(calls, ['bind', 'reachable?', 'reachable?']);
      await live.close();
    });

    test('is not used when Wi-Fi did not come on', () async {
      wifi.enableError = TimeoutException('no reply');
      final live = cubit();

      await live.start();
      await live.close();

      expect(networkCalls(), isEmpty);
    });

    test('is used only once across retries', () async {
      final live = cubit();
      await live.start();

      await live.retry();
      await live.retry();

      expect(networkCalls(), ['bind']);
      await live.close();
    });

    test('failing to use it still tries the video', () async {
      network.bindError = PlatformException(code: 'denied');
      final live = cubit();

      await live.start();

      expect(live.state.phase, LiveViewPhase.starting);
      await live.close();
    });

    test('is released when closing', () async {
      final live = cubit();
      await live.start();

      await live.close();

      expect(networkCalls(), ['bind', 'unbind']);
    });

    test('is not released when it was never used', () async {
      await cubit().close();

      expect(networkCalls(), isEmpty);
    });
  });

  test('openWifiSettings opens the phone\'s settings', () async {
    final live = cubit();

    await live.openWifiSettings();

    expect(networkCalls(), ['openSettings']);
    await live.close();
  });

  group('closing', () {
    test('hangs up and turns Wi-Fi off', () async {
      final live = cubit();
      await live.start();
      client.send(1);

      await live.close();

      expect(client.cancels, 1);
      expect(wifi.disables, 1);
    });

    test('ends the frames stream', () async {
      final live = cubit();
      await live.start();
      final done = live.frames.toList();

      await live.close();

      await expectLater(done, completes);
    });

    test('does not fail when turning Wi-Fi off fails', () async {
      wifi.disableError = const CameraDisconnectedException();
      final live = cubit();
      await live.start();

      await expectLater(live.close(), completes);
      expect(wifi.disables, 1);
    });

    test('stops checking for the network', () async {
      client.unreachableChecks = 1000;
      final live = cubit(networkTimeout: const Duration(minutes: 1));
      unawaited(live.start());
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await live.close();
      final checks = client.reachChecks;
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(client.reachChecks, checks);
      expect(client.framesCalls, 0);
    });

    test('while Wi-Fi is turning on, turns it off after, and does not '
        'stream', () async {
      final gate = wifi.enableGate = Completer<void>();
      final live = cubit();
      final started = live.start();
      await pumpEventQueue();

      final closed = live.close();
      gate.complete();
      await started;
      await closed;

      expect(wifi.log, ['enable', 'enabled', 'disable']);
      expect(client.reachChecks, 0);
      expect(client.framesCalls, 0);
    });

    test('before starting does not touch Wi-Fi', () async {
      await cubit().close();

      expect(wifi.disables, 0);
    });
  });
}
