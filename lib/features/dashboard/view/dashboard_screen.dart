import 'dart:async';

import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/dashboard/widgets/camera_card.dart';
import 'package:camera_trap_app/features/navigation/view/navigation_screen.dart';
import 'package:camera_trap_app/features/nearby/view/nearby_devices_screen.dart';
import 'package:camera_trap_app/features/settings/view/settings_screen.dart';
import 'package:camera_trap_app/features/shared/widgets/bluetooth_problem.dart';
import 'package:camera_trap_app/state/active_session_cubit.dart';
import 'package:camera_trap_app/state/bluetooth_cubit.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The user's cameras, each with its last known status and location, and
/// the connection to the one that's active.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  /// A camera whose Connect was tapped while Bluetooth wasn't ready: it
  /// connects once it is. Until then a banner says what's wrong.
  ///
  /// Bluetooth is only checked from the first Connect on, so opening the
  /// app doesn't touch it.
  String? _waitingForBluetooth;
  StreamSubscription<BleAvailability>? _bluetoothReady;

  @override
  void dispose() {
    _bluetoothReady?.cancel();
    super.dispose();
  }

  void _openConfiguration(CameraTrap camera) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ConfigurationScreen(cameraId: camera.id, name: camera.name),
      ),
    );
  }

  /// Doesn't connect: finding the camera needs only the GPS.
  void _openNavigation(CameraTrap camera) {
    Navigator.of(context).push(NavigationScreen.route(camera.id));
  }

  void _openNearby() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NearbyDevicesScreen()),
    );
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  void _connect(String cameraId) {
    // Reading it the first time starts the Bluetooth check.
    final bluetooth = context.read<BluetoothCubit>();
    if (bluetooth.state == BleAvailability.ready) {
      _stopWaiting();
      setState(() => _waitingForBluetooth = null);
      context.read<ActiveSessionCubit>().connect(cameraId);
    } else {
      setState(() => _waitingForBluetooth = cameraId);
      // Subscribed right away, so a quick "ready" can't slip past.
      _bluetoothReady?.cancel();
      _bluetoothReady = bluetooth.stream
          .where((availability) => availability == BleAvailability.ready)
          .listen((_) => _onBluetoothReady());
    }
  }

  void _onBluetoothReady() {
    _stopWaiting();
    final waiting = _waitingForBluetooth;
    if (waiting == null || !mounted) return;
    setState(() => _waitingForBluetooth = null);
    context.read<ActiveSessionCubit>().connect(waiting);
  }

  void _stopWaiting() {
    _bluetoothReady?.cancel();
    _bluetoothReady = null;
  }

  Future<void> _sleep(CameraSessionCubit session) async {
    try {
      await session.sleep();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Could not put the camera to sleep')),
        );
    }
  }

  Widget _card(CameraTrap camera, CameraSessionCubit? active) {
    final disconnect = context.read<ActiveSessionCubit>().disconnect;
    CameraCard card(CameraSessionState? session) => CameraCard(
      key: ValueKey(camera.id),
      cameraTrap: camera,
      session: session,
      onTap: () => _openConfiguration(camera),
      onConnect: () => _connect(camera.id),
      onCancel: disconnect,
      onDisconnect: disconnect,
      onSleep: active == null ? null : () => _sleep(active),
      onNavigate: () => _openNavigation(camera),
    );

    if (active == null || active.cameraId != camera.id) return card(null);
    return BlocBuilder<CameraSessionCubit, CameraSessionState>(
      bloc: active,
      builder: (context, session) => card(session),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final active = context.watch<ActiveSessionCubit>().state;

    return Scaffold(
      appBar: AppBar(
        title: Text('Camera Traps', style: text.titleLarge),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_waitingForBluetooth != null)
            BlocBuilder<BluetoothCubit, BleAvailability>(
              builder: (context, availability) {
                final problem = BluetoothProblem.of(
                  availability,
                  context.read<BluetoothCubit>(),
                );
                if (problem == null) return const SizedBox.shrink();
                return _BluetoothBanner(
                  problem: problem,
                  onDismiss: () {
                    _stopWaiting();
                    setState(() => _waitingForBluetooth = null);
                  },
                );
              },
            ),
          Expanded(
            child: BlocBuilder<CamerasCubit, CamerasState>(
              builder: (context, state) => switch (state) {
                CamerasLoading() => const Center(
                  child: CircularProgressIndicator(),
                ),
                CamerasError(:final message) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(message),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: () => context.read<CamerasCubit>().load(),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
                CamerasLoaded(:final cameras) when cameras.isEmpty =>
                  const Center(child: Text('No cameras yet, tap + to add one')),
                CamerasLoaded(:final cameras) => ListView.builder(
                  // Room for the last card's buttons above the + button.
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: cameras.length,
                  itemBuilder: (context, index) =>
                      _card(cameras[index], active),
                ),
              },
            ),
          ),
        ],
      ),
      // Adding a camera starts with finding it nearby.
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add camera',
        onPressed: _openNearby,
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// Why connecting has to wait for Bluetooth, with what can fix it.
class _BluetoothBanner extends StatelessWidget {
  const _BluetoothBanner({required this.problem, required this.onDismiss});

  final BluetoothProblem problem;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final label = problem.actionLabel;
    return MaterialBanner(
      key: const Key('bluetooth_banner'),
      leading: Icon(problem.icon),
      content: Text(problem.text, key: const Key('bluetooth_problem')),
      actions: [
        TextButton(onPressed: onDismiss, child: const Text('Cancel')),
        if (label != null)
          TextButton(onPressed: problem.onAction, child: Text(label)),
      ],
    );
  }
}
