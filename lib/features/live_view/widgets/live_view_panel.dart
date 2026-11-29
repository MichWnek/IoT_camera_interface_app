import 'package:camera_trap_app/data/stream/camera_stream_client.dart';
import 'package:camera_trap_app/data/stream/wifi_network.dart';
import 'package:camera_trap_app/features/live_view/widgets/mjpeg_view.dart';
import 'package:camera_trap_app/features/live_view/widgets/wifi_instructions.dart';
import 'package:camera_trap_app/state/camera_session_cubit.dart';
import 'package:camera_trap_app/state/live_view_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Live video from the camera over its Wi-Fi, as a section of the camera
/// screen that opens on demand.
///
/// Opening turns the camera's Wi-Fi on over Bluetooth, through the
/// screen's [CameraSessionCubit]; closing turns it off. The video's
/// [LiveViewCubit] lives inside the section, which [ExpansionTile] only
/// builds while open, so the two go together.
class LiveViewPanel extends StatefulWidget {
  const LiveViewPanel({super.key, required this.canOpen});

  /// Opening needs a connected camera that takes commands. Once open, the
  /// panel can still be closed when that's no longer true: the video
  /// doesn't need Bluetooth.
  final bool canOpen;

  @override
  State<LiveViewPanel> createState() => _LiveViewPanelState();
}

class _LiveViewPanelState extends State<LiveViewPanel> {
  final _controller = ExpansibleController();
  bool _open = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subtitle = _open
        ? 'Close to turn the camera’s Wi-Fi off'
        : widget.canOpen
        ? 'Turns on the camera’s Wi-Fi'
        : 'Connect to the camera to watch';

    return BlocListener<CameraSessionCubit, CameraSessionState>(
      // Sleep and Restart end the session on purpose, and the camera's
      // Wi-Fi with it. A lost connection doesn't: the video may go on.
      listenWhen: (previous, current) =>
          previous.isConnected && current.phase == SessionPhase.idle,
      listener: (context, _) => _controller.collapse(),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: const Key('live_view_tile'),
          controller: _controller,
          enabled: widget.canOpen || _open,
          leading: const Icon(Icons.videocam_outlined),
          title: Text('Live view', style: text.titleMedium),
          subtitle: Text(subtitle, style: text.bodySmall),
          onExpansionChanged: (open) => setState(() => _open = open),
          // Square corners inside the card, which already has its own.
          shape: const Border(),
          collapsedShape: const Border(),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BlocProvider(
              create: (context) {
                final session = context.read<CameraSessionCubit>();
                return LiveViewCubit(
                  enableWifi: session.enableWifi,
                  disableWifi: session.disableWifi,
                  client: context.read<CameraStreamClient>(),
                  network: context.read<WifiNetwork>(),
                )..start();
              },
              child: const _LiveViewContent(),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the open panel shows, by phase.
class _LiveViewContent extends StatelessWidget {
  const _LiveViewContent();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final live = context.watch<LiveViewCubit>();
    final state = live.state;
    final access = state.access;
    final session = context.watch<CameraSessionCubit>().state;
    final status = session.status;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!session.isConnected) ...[
          const _Note(
            key: Key('bluetooth_lost_note'),
            icon: Icons.bluetooth_disabled,
            text:
                'Bluetooth is disconnected. The video can keep going; the '
                'camera turns its Wi-Fi off by itself 10 minutes after the '
                'last viewer leaves.',
          ),
          const SizedBox(height: 16),
        ],
        ...switch (state.phase) {
          LiveViewPhase.enablingWifi => [
            const _Progress('Turning on the camera’s Wi-Fi…'),
          ],
          LiveViewPhase.waitingForNetwork => [
            if (access != null)
              WifiInstructions(
                access: access,
                onOpenSettings: live.openWifiSettings,
              ),
            const SizedBox(height: 16),
            _Progress('Waiting for the phone to join ${access?.ssid}…'),
          ],
          LiveViewPhase.starting || LiveViewPhase.streaming => [
            MjpegView(frames: live.frames, initialFrame: live.lastFrame),
            const SizedBox(height: 8),
            Text(
              [
                if (state.phase == LiveViewPhase.starting)
                  'Starting video…'
                else
                  'Live',
                if (access != null) 'on ${access.ssid}',
                if (status != null && status.wifiOn)
                  _viewers(status.streamClients),
              ].join(' · '),
              key: const Key('live_caption'),
              style: text.bodySmall,
            ),
          ],
          LiveViewPhase.failed => [
            _Failure(
              message: state.message ?? 'Something went wrong',
              onRetry: live.retry,
            ),
            // Most failures mean the phone isn't on the camera's network
            // (any more), so the details stay at hand.
            if (access != null) ...[
              const SizedBox(height: 16),
              WifiInstructions(
                access: access,
                onOpenSettings: live.openWifiSettings,
              ),
            ],
          ],
        },
      ],
    );
  }

  static String _viewers(int count) =>
      count == 1 ? '1 viewer' : '$count viewers';
}

class _Progress extends StatelessWidget {
  const _Progress(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            message,
            key: const Key('live_progress'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, color: colors.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    key: const Key('live_error'),
                    style: text.bodyMedium?.copyWith(
                      color: colors.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const Key('live_retry_button'),
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: colors.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
