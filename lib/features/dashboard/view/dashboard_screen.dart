import 'package:camera_trap_app/data/camera_service.dart';
import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/data/models/camera_trap.dart';
import 'package:camera_trap_app/features/configuration/view/configuration_screen.dart';
import 'package:camera_trap_app/features/dashboard/widgets/add_camera_dialog.dart';
import 'package:camera_trap_app/features/dashboard/widgets/camera_card.dart';
import 'package:camera_trap_app/features/settings/view/settings_screen.dart';
import 'package:camera_trap_app/state/cameras_cubit.dart';
import 'package:camera_trap_app/state/cameras_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  Future<void> _openConfiguration(
    BuildContext context,
    CameraTrap camera,
  ) async {
    final service = context.read<CameraService>();
    final navigator = Navigator.of(context);
    CameraConfig initialConfig;
    try {
      initialConfig = await service.loadConfig(camera.id);
    } catch (_) {
      initialConfig = CameraConfig.defaults;
    }
    if (!context.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ConfigurationScreen(
          cameraId: camera.id,
          initialConfig: initialConfig,
        ),
      ),
    );
  }

  Future<void> _openAddCameraDialog(BuildContext context) async {
    final cubit = context.read<CamerasCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => AddCameraDialog(
        onAdd: ({required name, required bleMac}) async {
          await cubit.addCamera(name: name, bleMac: bleMac);
        },
      ),
    );
    if (added == true && context.mounted) {
      messenger.showSnackBar(const SnackBar(content: Text('Camera added')));
    }
  }

  void _openSettings(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('Camera Traps', style: text.titleLarge),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () => _openSettings(context),
          ),
        ],
      ),
      body: BlocBuilder<CamerasCubit, CamerasState>(
        builder: (context, state) => switch (state) {
          CamerasLoading() => const Center(child: CircularProgressIndicator()),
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
          CamerasLoaded(:final cameras) when cameras.isEmpty => const Center(
            child: Text('No cameras yet, tap + to add one'),
          ),
          CamerasLoaded(:final cameras) => ListView.builder(
            itemCount: cameras.length,
            itemBuilder: (context, index) => CameraCard(
              cameraTrap: cameras[index],
              onTap: () => _openConfiguration(context, cameras[index]),
            ),
          ),
        },
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('add_camera_button'),
        tooltip: 'Add camera',
        onPressed: () => _openAddCameraDialog(context),
        child: const Icon(Icons.add),
      ),
    );
  }
}
