import 'package:camera_trap_app/data/ble/ble_adapter.dart';
import 'package:camera_trap_app/data/ble/ble_types.dart';
import 'package:camera_trap_app/data/camera/camera_protocol.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/shared/widgets/bluetooth_problem.dart';
import 'package:camera_trap_app/state/bluetooth_cubit.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/scan_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Lists camera traps in range, strongest signal first. Also guides the user
/// through permissions and switching Bluetooth on.
class NearbyDevicesScreen extends StatelessWidget {
  const NearbyDevicesScreen({super.key});

  /// Long enough to catch a sleeping camera's periodic wake-up (every 5 min
  /// by default).
  static const scanDuration = Duration(minutes: 6);

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => ScanCubit(
        context.read<BleAdapter>(),
        scanDuration: scanDuration,
        withServices: const [CameraProtocol.serviceUuid],
      ),
      child: const _NearbyDevicesView(),
    );
  }
}

class _NearbyDevicesView extends StatefulWidget {
  const _NearbyDevicesView();

  @override
  State<_NearbyDevicesView> createState() => _NearbyDevicesViewState();
}

class _NearbyDevicesViewState extends State<_NearbyDevicesView> {
  @override
  void initState() {
    super.initState();
    if (context.read<BluetoothCubit>().state == BleAvailability.ready) {
      context.read<ScanCubit>().start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return RecheckBluetoothOnResume(
      child: BlocListener<BluetoothCubit, BleAvailability>(
        // Start scanning as soon as Bluetooth becomes usable.
        listenWhen: (previous, current) =>
            previous != BleAvailability.ready &&
            current == BleAvailability.ready,
        listener: (context, _) => context.read<ScanCubit>().start(),
        child: Scaffold(
          appBar: AppBar(
            title: Text('Nearby camera traps', style: text.titleLarge),
          ),
          body: BlocBuilder<BluetoothCubit, BleAvailability>(
            builder: (context, availability) {
              if (availability == BleAvailability.checking) {
                return const Center(child: CircularProgressIndicator());
              }
              final problem = BluetoothProblem.of(
                availability,
                context.read<BluetoothCubit>(),
              );
              return problem == null
                  ? const _ScanResults()
                  : _Message(problem: problem);
            },
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.problem});

  final BluetoothProblem problem;

  @override
  Widget build(BuildContext context) {
    final label = problem.actionLabel;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(problem.icon, size: 48),
            const SizedBox(height: 16),
            Text(problem.text, textAlign: TextAlign.center),
            if (label != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: problem.onAction, child: Text(label)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScanResults extends StatelessWidget {
  const _ScanResults();

  static String displayName(BleScanResult device) =>
      device.hasName ? device.name : 'Camera trap';

  void _open(BuildContext context, BleScanResult device) {
    // Android connects less reliably while a scan is running.
    context.read<ScanCubit>().stop();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ConfigurationScreen(cameraId: device.id, name: displayName(device)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scan = context.watch<ScanCubit>().state;
    // Rebuilds when a camera is added, to mark it as saved.
    context.watch<CamerasCubit>();
    final cameras = context.read<CamerasCubit>();
    final devices = scan.results;
    final error = scan.error;

    return Column(
      children: [
        if (scan.isScanning) const LinearProgressIndicator(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Cameras sleep to save battery. Wave in front of one’s '
                  'motion sensor to wake it up, or keep this screen open: '
                  'they also wake up every few minutes.',
                  style: text.bodySmall,
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const Key('scan_button'),
                onPressed: scan.isScanning
                    ? () => context.read<ScanCubit>().stop()
                    : () => context.read<ScanCubit>().start(),
                icon: Icon(scan.isScanning ? Icons.stop : Icons.refresh),
                label: Text(scan.isScanning ? 'Stop' : 'Scan again'),
              ),
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(error, style: text.bodyMedium),
          ),
        Expanded(
          child: devices.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      scan.isScanning
                          ? 'Looking for camera traps…'
                          : 'No camera traps found. On Android 11 and older, '
                                'Location must also be switched on to scan.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: devices.length,
                  itemBuilder: (context, index) {
                    final device = devices[index];
                    final saved = cameras.isSaved(device.id);
                    return ListTile(
                      leading: Icon(_signalIcon(device.rssi)),
                      title: Text(displayName(device)),
                      subtitle: Text(
                        saved ? '${device.id} · Saved' : device.id,
                      ),
                      trailing: Text('${device.rssi} dBm'),
                      onTap: () => _open(context, device),
                    );
                  },
                ),
        ),
      ],
    );
  }

  static IconData _signalIcon(int rssi) => switch (rssi) {
    >= -60 => Icons.signal_cellular_alt,
    >= -80 => Icons.signal_cellular_alt_2_bar,
    _ => Icons.signal_cellular_alt_1_bar,
  };
}
