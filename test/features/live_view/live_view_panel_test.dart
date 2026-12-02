import 'package:camera_trap_app/data/fake/fake_camera_service.dart';
import 'package:camera_trap_app/data/fake/fake_camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/wifi_network.dart';
import 'package:camera_trap_app/features/live_view/widgets/live_view_panel.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:camera_trap_app/state/live_view_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../fakes/fake_wifi_network.dart';

const _cameraId = 'cam';
final _ssid = FakeCameraService.wifi.ssid;

final _tile = find.byKey(const Key('live_view_tile'));
final _video = find.byKey(const Key('live_video'));
final _error = find.byKey(const Key('live_error'));
final _retry = find.byKey(const Key('live_retry_button'));

/// Lets fake time pass. Not pumpAndSettle: spinners and video never settle.
Future<void> _wait(WidgetTester tester, [int steps = 10]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Shows the panel the way the camera screen does, with a session to a
/// fake camera, connected unless [connect] is false.
Future<CameraSessionCubit> _pumpPanel(
  WidgetTester tester, {
  required FakeCameraService service,
  required CameraStreamClient client,
  WifiNetwork? network,
  bool connect = true,
}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final session = CameraSessionCubit(service, _cameraId);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<CameraStreamClient>.value(value: client),
        RepositoryProvider<WifiNetwork>.value(
          value: network ?? FakeWifiNetwork(),
        ),
      ],
      child: BlocProvider.value(
        value: session,
        child: MaterialApp(
          home: Scaffold(
            body: BlocBuilder<CameraSessionCubit, CameraSessionState>(
              builder: (context, state) => ListView(
                children: [LiveViewPanel(canOpen: state.canCommand)],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (connect) {
    session.connect();
    await _wait(tester, 3);
    expect(session.state.isConnected, isTrue);
  }
  return session;
}

Future<void> _toggle(WidgetTester tester) async {
  await tester.tap(find.text('Live view'));
  await _wait(tester);
}

/// Closing the session ends the fake connection's timer, which a widget
/// test must not leave running.
Future<void> _end(WidgetTester tester, CameraSessionCubit session) async {
  await tester.pumpWidget(const SizedBox());
  await session.close();
}

FakeCameraService _service({bool failWifi = false}) => FakeCameraService(
  delay: Duration.zero,
  statusInterval: const Duration(hours: 1),
  failWifi: failWifi,
);

void main() {
  testWidgets('starts closed, without touching Wi-Fi', (tester) async {
    final service = _service();
    final session = await _pumpPanel(
      tester,
      service: service,
      client: FakeCameraStreamClient(),
    );

    expect(find.text('Turns on the camera’s Wi-Fi'), findsOneWidget);
    expect(_video, findsNothing);
    expect(service.connections.last.commands, isEmpty);
    await _end(tester, session);
  });

  testWidgets('can\'t be opened while not connected', (tester) async {
    final session = await _pumpPanel(
      tester,
      service: _service(),
      client: FakeCameraStreamClient(),
      connect: false,
    );

    expect(find.text('Connect to the camera to watch'), findsOneWidget);
    expect(tester.widget<ExpansionTile>(_tile).enabled, isFalse);
    await _end(tester, session);
  });

  testWidgets('opening shows the camera\'s Wi-Fi while waiting for the phone '
      'to join', (tester) async {
    final session = await _pumpPanel(
      tester,
      service: _service(),
      client: FakeCameraStreamClient(reachableAfter: 1000000),
    );

    await _toggle(tester);

    expect(find.text(_ssid), findsOneWidget);
    expect(find.text('camtrap123'), findsOneWidget);
    expect(find.textContaining('stay connected'), findsOneWidget);
    expect(
      find.textContaining('mobile data'),
      findsNothing,
      reason: 'the app uses the camera\'s Wi-Fi itself',
    );
    expect(find.textContaining('Waiting for the phone to join'), findsOne);
    expect(_video, findsNothing);
    await _end(tester, session);
  });

  testWidgets('Open Wi-Fi settings opens the phone\'s settings', (
    tester,
  ) async {
    final network = FakeWifiNetwork();
    final session = await _pumpPanel(
      tester,
      service: _service(),
      client: FakeCameraStreamClient(reachableAfter: 1000000),
      network: network,
    );
    await _toggle(tester);

    await tester.tap(find.byKey(const Key('open_wifi_settings')));
    await tester.pump();

    expect(network.log, ['bind', 'openSettings']);
    await _end(tester, session);
  });

  testWidgets('the password can be copied', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final session = await _pumpPanel(
      tester,
      service: _service(),
      client: FakeCameraStreamClient(reachableAfter: 1000000),
    );
    await _toggle(tester);

    await tester.tap(find.byTooltip('Copy password'));
    await tester.pump();

    expect(copied, ['camtrap123']);
    expect(find.text('Password copied'), findsOneWidget);
    await _end(tester, session);
  });

  testWidgets('shows the video once the camera answers', (tester) async {
    final service = _service();
    final client = FakeCameraStreamClient();
    final session = await _pumpPanel(tester, service: service, client: client);

    await _toggle(tester);

    expect(_video, findsOneWidget);
    expect(find.textContaining('Live · on $_ssid'), findsOneWidget);
    expect(find.text('camtrap123'), findsNothing, reason: 'joined already');
    expect(service.connections.last.commands, ['ENABLE_WIFI']);
    expect(client.openStreams, 1);
    await _end(tester, session);
  });

  testWidgets('closing turns the camera\'s Wi-Fi off, hangs up and lets the '
      'phone pick its network again', (tester) async {
    final service = _service();
    final client = FakeCameraStreamClient();
    final network = FakeWifiNetwork();
    final session = await _pumpPanel(
      tester,
      service: service,
      client: client,
      network: network,
    );
    await _toggle(tester);

    await _toggle(tester);

    expect(_video, findsNothing);
    expect(service.connections.last.commands, ['ENABLE_WIFI', 'DISABLE_WIFI']);
    expect(client.openStreams, 0);
    expect(network.log, ['bind', 'unbind']);
    expect(find.text('Turns on the camera’s Wi-Fi'), findsOneWidget);
    await _end(tester, session);
  });

  testWidgets('says why the video failed, and Try again retries', (
    tester,
  ) async {
    final client = FakeCameraStreamClient(
      error: const CameraStreamException(503, 'camera not available'),
    );
    final session = await _pumpPanel(
      tester,
      service: _service(),
      client: client,
    );
    await _toggle(tester);

    expect(find.text(LiveViewCubit.cameraNotReadyMessage), findsOneWidget);
    expect(find.text(_ssid), findsOneWidget, reason: 'details stay at hand');

    client.error = null;
    await tester.tap(_retry);
    await _wait(tester);

    expect(_error, findsNothing);
    expect(_video, findsOneWidget);
    await _end(tester, session);
  });

  testWidgets('says so when the camera can\'t turn Wi-Fi on', (tester) async {
    final session = await _pumpPanel(
      tester,
      service: _service(failWifi: true),
      client: FakeCameraStreamClient(),
    );
    await _toggle(tester);

    expect(
      find.text(LiveViewCubit.wifiRefusedMessage('softAP start failed')),
      findsOneWidget,
    );
    expect(_retry, findsOneWidget);
    expect(find.text(_ssid), findsNothing);
    await _end(tester, session);
  });

  testWidgets('losing Bluetooth keeps the video open and explains that Wi-Fi '
      'stays on for a while', (tester) async {
    final service = _service();
    final session = await _pumpPanel(
      tester,
      service: service,
      client: FakeCameraStreamClient(),
    );
    await _toggle(tester);
    expect(find.byKey(const Key('bluetooth_lost_note')), findsNothing);

    await service.connections.last.loseConnection();
    await _wait(tester, 2);

    expect(find.byKey(const Key('bluetooth_lost_note')), findsOneWidget);
    expect(_video, findsOneWidget);
    expect(
      tester.widget<ExpansionTile>(_tile).enabled,
      isTrue,
      reason: 'still closable',
    );
    await _end(tester, session);
  });

  testWidgets('closes itself when the camera is put to sleep', (tester) async {
    final client = FakeCameraStreamClient();
    final session = await _pumpPanel(
      tester,
      service: _service(),
      client: client,
    );
    await _toggle(tester);
    expect(_video, findsOneWidget);

    await session.sleep();
    await _wait(tester);

    expect(_video, findsNothing);
    expect(client.openStreams, 0);
    expect(find.text('Connect to the camera to watch'), findsOneWidget);
    await _end(tester, session);
  });
}
