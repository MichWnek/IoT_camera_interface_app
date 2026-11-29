import 'dart:async';

import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_event.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/features/configuration/widgets/config_panel.dart';
import 'package:camera_trap_app/features/configuration/widgets/connection_panel.dart';
import 'package:camera_trap_app/features/live_view/widgets/live_view_panel.dart';
import 'package:camera_trap_app/features/navigation/store_location_flow.dart';
import 'package:camera_trap_app/features/navigation/widgets/location_panel.dart';
import 'package:camera_trap_app/features/shared/widgets/bluetooth_problem.dart';
import 'package:camera_trap_app/features/shared/widgets/status_summary.dart';
import 'package:camera_trap_app/state/bluetooth_cubit.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// One camera: connects to it while open, shows its status and lets the
/// user change its configuration and send it commands.
///
/// Works for saved cameras (from the dashboard) and ones just found nearby;
/// the latter can be added to the user's cameras from here.
class ConfigurationScreen extends StatelessWidget {
  const ConfigurationScreen({
    super.key,
    required this.cameraId,
    required this.name,
  });

  final String cameraId;
  final String name;

  @override
  Widget build(BuildContext context) {
    // Connecting starts once Bluetooth is ready; see _ConfigurationViewState.
    return BlocProvider(
      create: (context) =>
          CameraSessionCubit(context.read<CameraService>(), cameraId),
      child: _ConfigurationView(cameraId: cameraId, name: name),
    );
  }
}

/// E.g. "Animal detected: fox (87%), 2 of 3 frames".
String describeEvent(CameraEvent event) {
  final what = event.className.isEmpty
      ? 'nothing recognised'
      : '${event.className} (${event.scorePercent}%)';
  return event.isAnimal
      ? 'Animal detected: $what, ${event.hits} of ${event.framesChecked} frames'
      : 'Motion, but no animal: best guess $what';
}

class _ConfigurationView extends StatefulWidget {
  const _ConfigurationView({required this.cameraId, required this.name});

  final String cameraId;
  final String name;

  @override
  State<_ConfigurationView> createState() => _ConfigurationViewState();
}

class _ConfigurationViewState extends State<_ConfigurationView> {
  /// What the camera has, as far as the app knows.
  late CameraConfig _saved;

  /// What the user is editing.
  late CameraConfig _draft;

  /// Whether [_saved] came from the camera, rather than the defaults.
  late bool _savedIsFromCamera;

  bool _pinging = false;
  bool _applying = false;
  bool _sendingCommand = false;
  bool _storingLocation = false;

  /// Kept for [dispose], where the context can no longer be used.
  late final CamerasCubit _cameras;

  @override
  void initState() {
    super.initState();
    _cameras = context.read<CamerasCubit>();
    final known = _camera(_cameras.state)?.config;
    _saved = _draft = known ?? CameraConfig.defaults;
    _savedIsFromCamera = known != null;
    // Otherwise the Bluetooth listener in build connects once it's ready.
    if (context.read<BluetoothCubit>().state == BleAvailability.ready) {
      context.read<CameraSessionCubit>().connect();
    }
  }

  /// Leaving while connected offers to put the camera to sleep: otherwise
  /// it stays awake (service mode) for up to 5 minutes, using battery.
  Future<void> _onLeave() async {
    final navigator = Navigator.of(context);
    final session = context.read<CameraSessionCubit>();
    final sleep = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Put the camera to sleep?'),
        content: const Text(
          'Otherwise it stays awake for up to 5 minutes, using battery.',
        ),
        actions: [
          TextButton(
            key: const Key('leave_awake_button'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Leave awake'),
          ),
          FilledButton(
            key: const Key('sleep_and_leave_button'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sleep'),
          ),
        ],
      ),
    );
    if (sleep == null || !mounted) return; // dismissed: stay
    if (sleep) {
      try {
        await session.sleep();
      } catch (_) {
        // Leaving anyway; the camera sleeps by itself after 5 minutes.
      }
    } else if (session.state.status?.wifiOn ?? false) {
      // The live view turns Wi-Fi off when it closes, but leaving closes the
      // Bluetooth session in the same moment, before that command could go
      // out. Sleeping turns Wi-Fi off anyway.
      try {
        await session.disableWifi();
      } catch (_) {
        // Leaving anyway; the camera turns Wi-Fi off after 10 minutes
        // without viewers.
      }
    }
    if (mounted) navigator.pop();
  }

  /// Leaving closes the session without it emitting "disconnected", so the
  /// listener in build doesn't see it: mark the camera offline here, or the
  /// dashboard would keep showing it as connected.
  @override
  void dispose() {
    _cameras.markOffline(widget.cameraId);
    super.dispose();
  }

  CameraTrap? _camera(CamerasState state) => switch (state) {
    CamerasLoaded loaded => loaded.byId(widget.cameraId),
    _ => null,
  };

  /// The camera's configuration arrived: when connecting, or after applying.
  /// Edits in progress are kept.
  void _onCameraConfig(CameraConfig config) {
    setState(() {
      if (_draft == _saved) _draft = config;
      _saved = config;
      _savedIsFromCamera = true;
    });
  }

  void _showMessage(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  static String _failure(Object error) => switch (error) {
    TimeoutException() => 'No response from camera',
    CameraCommandException(:final message) => 'The camera refused: $message',
    CameraDisconnectedException() => 'Not connected to the camera',
    _ => 'Something went wrong',
  };

  Future<void> _ping() async {
    final session = context.read<CameraSessionCubit>();
    setState(() => _pinging = true);
    String message;
    try {
      final rtt = await session.ping().timeout(const Duration(seconds: 5));
      message = 'Echo in ${rtt.inMilliseconds} ms';
    } catch (e) {
      message = _failure(e);
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
    if (!mounted) return;
    _showMessage(message);
  }

  Future<void> _apply() async {
    final session = context.read<CameraSessionCubit>();
    setState(() => _applying = true);
    String message;
    try {
      final stored = await session.applyConfig(_draft);
      if (mounted) _onCameraConfig(stored);
      message = 'Configuration applied';
    } on TimeoutException {
      message = 'No response from camera, configuration not applied';
    } on CameraCommandException catch (e) {
      message = 'The camera refused the configuration: ${e.message}';
    } catch (_) {
      message = 'Could not apply configuration';
    } finally {
      if (mounted) setState(() => _applying = false);
    }
    if (!mounted) return;
    _showMessage(message);
  }

  void _reset() {
    setState(() => _draft = _saved);
    _showMessage('Configuration reset');
  }

  /// Runs a device command, with the buttons disabled meanwhile.
  Future<void> _command(
    Future<void> Function(CameraSessionCubit session) command, {
    String? done,
  }) async {
    final session = context.read<CameraSessionCubit>();
    setState(() => _sendingCommand = true);
    String? message = done;
    try {
      await command(session);
    } catch (e) {
      message = _failure(e);
    } finally {
      if (mounted) setState(() => _sendingCommand = false);
    }
    if (!mounted || message == null) return;
    _showMessage(message);
  }

  Future<void> _storeLocation() async {
    setState(() => _storingLocation = true);
    try {
      await storeCameraLocation(
        context,
        cameraId: widget.cameraId,
        name: widget.name,
      );
    } finally {
      if (mounted) setState(() => _storingLocation = false);
    }
  }

  void _addToCameras(CameraSessionState session) {
    context.read<CamerasCubit>().addCamera(
      CameraTrap(
        id: widget.cameraId,
        name: widget.name,
        bleMac: widget.cameraId,
        status: session.status,
        config: session.config,
      ),
    );
    _showMessage(
      'Added to your cameras',
      // Right after adding is the natural moment: the user is at the camera.
      action: session.isConnected
          ? SnackBarAction(label: 'Store location', onPressed: _storeLocation)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final session = context.watch<CameraSessionCubit>().state;
    final cameras = context.select<CamerasCubit, CamerasState>(
      (cubit) => cubit.state,
    );
    final camera = _camera(cameras);
    final canAdd = cameras is CamerasLoaded && camera == null;

    final bluetoothProblem = BluetoothProblem.of(
      context.watch<BluetoothCubit>().state,
      context.read<BluetoothCubit>(),
    );
    final connected = session.isConnected;
    final hasChanges = _saved != _draft;
    // During a detection the camera answers nothing else.
    final canCommand = session.canCommand && !_sendingCommand;
    final lastEvent = session.lastEvent;
    final lastEventTime = lastEvent?.time;

    return MultiBlocListener(
      listeners: [
        BlocListener<BluetoothCubit, BleAvailability>(
          listener: (context, availability) {
            final session = context.read<CameraSessionCubit>();
            if (availability == BleAvailability.ready) {
              if (!session.state.isConnected && !session.state.isBusy) {
                session.connect();
              }
            } else if (session.state.isBusy) {
              // Searching can't work now; the panel says why.
              session.cancel();
            }
          },
        ),
        BlocListener<CameraSessionCubit, CameraSessionState>(
          listenWhen: (previous, current) =>
              current.config != null && previous.config != current.config,
          listener: (context, session) {
            _onCameraConfig(session.config!);
            context.read<CamerasCubit>().recordConfig(
              widget.cameraId,
              session.config!,
            );
          },
        ),
        BlocListener<CameraSessionCubit, CameraSessionState>(
          listenWhen: (previous, current) =>
              current.status != null && previous.status != current.status,
          listener: (context, session) => context
              .read<CamerasCubit>()
              .recordStatus(widget.cameraId, session.status!),
        ),
        BlocListener<CameraSessionCubit, CameraSessionState>(
          listenWhen: (previous, current) =>
              previous.isConnected && !current.isConnected,
          listener: (context, _) =>
              context.read<CamerasCubit>().markOffline(widget.cameraId),
        ),
        BlocListener<CameraSessionCubit, CameraSessionState>(
          // Only new detections, not the one read when connecting.
          listenWhen: (previous, current) =>
              current.liveEventCount != previous.liveEventCount,
          listener: (context, session) =>
              _showMessage(describeEvent(session.lastEvent!)),
        ),
      ],
      child: PopScope(
        canPop: !connected,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _onLeave();
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.name, style: text.titleLarge),
            actions: [
              if (canAdd)
                IconButton(
                  key: const Key('add_camera_button'),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  tooltip: 'Add to my cameras',
                  onPressed: () => _addToCameras(session),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Status', style: text.titleMedium),
              const SizedBox(height: 4),
              StatusSummary(status: session.status ?? camera?.status),
              if (lastEvent != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Last detection: ${describeEvent(lastEvent)}'
                  '${lastEventTime == null ? '' : ' · ${formatDateTime(context, lastEventTime)}'}',
                  key: const Key('last_event'),
                ),
              ],
              const SizedBox(height: 16),
              ConnectionPanel(
                session: session,
                bluetoothProblem: bluetoothProblem,
                wakeIntervalMinutes: _savedIsFromCamera
                    ? _saved.wakeIntervalMinutes
                    : null,
                onConnect: () => context.read<CameraSessionCubit>().connect(),
                onCancel: () => context.read<CameraSessionCubit>().cancel(),
                onSleep: canCommand
                    ? () => _command((session) => session.sleep())
                    : null,
              ),
              const SizedBox(height: 16),
              LocationPanel(
                location: camera?.location,
                saved: camera != null,
                connected: connected,
                storing: _storingLocation,
                onStore: _storeLocation,
              ),
              const SizedBox(height: 16),
              LiveViewPanel(canOpen: canCommand),
              const SizedBox(height: 16),
              ConfigPanel(
                draft: _draft,
                hasChanges: hasChanges,
                connected: connected,
                fromCamera: _savedIsFromCamera,
                applying: _applying,
                onChanged: (config) => setState(() => _draft = config),
                onReset: hasChanges && !_applying ? _reset : null,
                // Only a connected camera can take the new configuration.
                onApply: hasChanges && session.canCommand && !_applying
                    ? _apply
                    : null,
              ),
              const SizedBox(height: 24),
              Text('Device', style: text.titleMedium),
              const SizedBox(height: 8),
              if (session.detecting)
                const Padding(
                  key: Key('detecting'),
                  padding: EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Detection running. The camera takes no other '
                          'commands until it’s done.',
                        ),
                      ),
                    ],
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const Key('test_button'),
                    onPressed: session.canCommand && !_pinging ? _ping : null,
                    child: const Text('Ping'),
                  ),
                  OutlinedButton(
                    key: const Key('trigger_button'),
                    onPressed: canCommand
                        ? () => _command(
                            (session) => session.trigger(),
                            done:
                                'Detection started, the result will show '
                                'here',
                          )
                        : null,
                    child: const Text('Test'),
                  ),
                  OutlinedButton(
                    key: const Key('reboot_button'),
                    onPressed: canCommand
                        ? () => _command((session) => session.reboot())
                        : null,
                    child: const Text('Restart'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
