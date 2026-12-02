import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:camera_trap_app/features/configuration/widgets/config_form.dart';
import 'package:flutter/material.dart';

/// The camera's configuration as a section of the camera screen that can
/// be closed to make room, e.g. for the live view. Starts open.
///
/// Holds no state of its own: the screen keeps the draft, so closing the
/// section never loses changes. While closed, the subtitle says whether
/// there are any.
class ConfigPanel extends StatelessWidget {
  const ConfigPanel({
    super.key,
    required this.draft,
    required this.hasChanges,
    required this.connected,
    required this.fromCamera,
    required this.applying,
    required this.onChanged,
    required this.onReset,
    required this.onApply,
  });

  /// What the user is editing.
  final CameraConfig draft;

  /// [draft] differs from what the camera has.
  final bool hasChanges;
  final bool connected;

  /// The configuration came from the camera, rather than the defaults.
  final bool fromCamera;

  /// An apply is in progress: the form is locked meanwhile.
  final bool applying;
  final ValueChanged<CameraConfig> onChanged;

  /// Null disables the button.
  final VoidCallback? onReset;
  final VoidCallback? onApply;

  /// E.g. "AI 60% · 1 of 3 frames · 10 s recording".
  static String summary(CameraConfig config) =>
      'AI ${(config.aiThreshold * 100).round()}% · '
      '${config.requiredHits} of ${config.framesToCheck} frames · '
      '${config.recordSeconds} s recording';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: const Key('config_tile'),
        initiallyExpanded: true,
        leading: const Icon(Icons.tune),
        title: Text('Configuration', style: text.titleMedium),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            hasChanges
                ? Text(
                    'Unsaved changes',
                    key: const Key('config_unsaved'),
                    style: text.bodySmall?.copyWith(color: colors.primary),
                  )
                : Text(
                    summary(draft),
                    key: const Key('config_summary'),
                    style: text.bodySmall,
                  ),
            if (!connected)
              Text(
                fromCamera ? 'The camera’s, as last read' : 'Defaults',
                style: text.bodySmall,
              ),
          ],
        ),
        // Square corners inside the card, which already has its own.
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!connected) ...[
            Text(
              fromCamera
                  ? 'Last read from the camera. Connect to apply changes.'
                  : 'Default settings. Connect to read the camera’s own '
                        'and apply changes.',
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
          ],
          ConfigForm(config: draft, enabled: !applying, onChanged: onChanged),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton(
                key: const Key('reset_button'),
                onPressed: onReset,
                child: const Text('Reset'),
              ),
              ElevatedButton(
                key: const Key('apply_button'),
                onPressed: onApply,
                child: Text(applying ? 'Applying…' : 'Apply'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
