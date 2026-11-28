import 'dart:math';

import 'package:camera_trap_app/data/models/camera_config.dart';
import 'package:flutter/material.dart';

/// Edits a [CameraConfig]. Every change is reported through [onChanged]; the
/// screen decides what to do with it.
class ConfigForm extends StatelessWidget {
  const ConfigForm({
    super.key,
    required this.config,
    required this.onChanged,
    this.enabled = true,
  });

  final CameraConfig config;
  final ValueChanged<CameraConfig> onChanged;
  final bool enabled;

  // Ranges too wide for a slider get presets. A value set some other way
  // (e.g. with the PC test tool) is added to the list, so it still shows.
  static const cooldownPresets = [0, 5, 10, 30, 60, 120, 300, 600, 1800, 3600];
  static const wakeIntervalPresets = [
    0, 1, 5, 10, 15, 30, 60, 120, 360, 720, 1440, //
  ];
  static const advertisePresets = [2, 5, 8, 10, 15, 30, 60, 120];

  static String formatSeconds(int seconds) {
    if (seconds == 0) return 'Off';
    if (seconds < 60) return '$seconds s';
    if (seconds % 3600 == 0) return '${seconds ~/ 3600} h';
    if (seconds % 60 == 0) return '${seconds ~/ 60} min';
    return '${seconds ~/ 60} min ${seconds % 60} s';
  }

  static String formatMinutes(int minutes) {
    if (minutes < 60) return '$minutes min';
    if (minutes % 60 == 0) return '${minutes ~/ 60} h';
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }

  void _change(CameraConfig next) {
    if (enabled) onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final frames = config.framesToCheck;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Detection', style: text.titleSmall),
        Text('AI Threshold: ${(config.aiThreshold * 100).round()}%'),
        Slider(
          key: const Key('ai_threshold_slider'),
          value: config.aiThreshold,
          min: CameraConfig.minAiThreshold,
          max: CameraConfig.maxAiThreshold,
          divisions: 20,
          onChanged: enabled
              ? (value) => _change(config.copyWith(aiThreshold: value))
              : null,
        ),
        Text('Frames to check: $frames'),
        Slider(
          key: const Key('frames_slider'),
          value: frames.toDouble(),
          min: CameraConfig.minFrames.toDouble(),
          max: CameraConfig.maxFrames.toDouble(),
          divisions: CameraConfig.maxFrames - CameraConfig.minFrames,
          onChanged: enabled
              ? (value) {
                  final next = value.round();
                  // Fewer frames can't need more animal frames than that.
                  _change(
                    config.copyWith(
                      framesToCheck: next,
                      requiredHits: min(config.requiredHits, next),
                    ),
                  );
                }
              : null,
        ),
        Text('Animal frames needed: ${config.requiredHits} of $frames'),
        // A slider from 1 to 1 has nothing to choose.
        if (frames > CameraConfig.minRequiredHits)
          Slider(
            key: const Key('hits_slider'),
            value: config.requiredHits.toDouble(),
            min: CameraConfig.minRequiredHits.toDouble(),
            max: frames.toDouble(),
            divisions: frames - CameraConfig.minRequiredHits,
            onChanged: enabled
                ? (value) =>
                      _change(config.copyWith(requiredHits: value.round()))
                : null,
          ),
        Text('Recording length: ${config.recordSeconds} s'),
        Slider(
          key: const Key('record_slider'),
          value: config.recordSeconds.toDouble(),
          min: CameraConfig.minRecordSeconds.toDouble(),
          max: CameraConfig.maxRecordSeconds.toDouble(),
          divisions:
              CameraConfig.maxRecordSeconds - CameraConfig.minRecordSeconds,
          onChanged: enabled
              ? (value) =>
                    _change(config.copyWith(recordSeconds: value.round()))
              : null,
        ),
        _PresetDropdown(
          key: const Key('cooldown_dropdown'),
          label: 'Ignore motion after an event',
          value: config.cooldownSeconds,
          presets: cooldownPresets,
          format: formatSeconds,
          onChanged: enabled
              ? (value) => _change(config.copyWith(cooldownSeconds: value))
              : null,
        ),
        const SizedBox(height: 16),
        Text('Connecting', style: text.titleSmall),
        _PresetDropdown(
          key: const Key('wake_interval_dropdown'),
          label: 'Wake up for the app',
          value: config.wakeIntervalMinutes,
          presets: wakeIntervalPresets,
          format: (minutes) => minutes == 0
              ? 'Never (only motion)'
              : 'Every ${formatMinutes(minutes)}',
          onChanged: enabled
              ? (value) => _change(config.copyWith(wakeIntervalMinutes: value))
              : null,
        ),
        _PresetDropdown(
          key: const Key('advertise_dropdown'),
          label: 'Stay connectable for',
          value: config.advertiseSeconds,
          presets: advertisePresets,
          format: formatSeconds,
          onChanged: enabled
              ? (value) => _change(config.copyWith(advertiseSeconds: value))
              : null,
        ),
        Text(
          'Waking up more often, or for longer, makes the camera quicker to '
          'connect to but uses more battery.',
          style: text.bodySmall,
        ),
      ],
    );
  }
}

class _PresetDropdown extends StatelessWidget {
  const _PresetDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.presets,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final int value;
  final List<int> presets;
  final String Function(int value) format;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final options = {...presets, value}.toList()..sort();
    final changed = onChanged;
    return Row(
      children: [
        Expanded(child: Text(label)),
        DropdownButton<int>(
          value: value,
          items: [
            for (final option in options)
              DropdownMenuItem(value: option, child: Text(format(option))),
          ],
          onChanged: changed == null
              ? null
              : (selected) {
                  if (selected != null) changed(selected);
                },
        ),
      ],
    );
  }
}
