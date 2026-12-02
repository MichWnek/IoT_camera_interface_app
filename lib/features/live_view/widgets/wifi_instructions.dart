import 'package:camera_trap_app/data/models/wifi_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// How to connect the phone to the camera's Wi-Fi, with the network name
/// and password ready to copy.
class WifiInstructions extends StatelessWidget {
  const WifiInstructions({
    super.key,
    required this.access,
    required this.onOpenSettings,
  });

  final WifiAccess access;

  /// Opens the phone's Wi-Fi settings.
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final hotspot = access.mode == WifiMode.accessPoint;

    final steps = hotspot
        ? [
            'Open the phone’s Wi-Fi settings.',
            'Choose ${access.ssid} and enter the password.',
            'If the phone says the network has no internet, choose to stay '
                'connected.',
            'Come back here. The video starts by itself.',
          ]
        : [
            'The camera is on ${access.ssid} (test mode). Connect the phone '
                'to the same network.',
            'Come back here. The video starts by itself.',
          ];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Connect the phone to the camera’s Wi-Fi',
              style: text.titleMedium,
            ),
            const SizedBox(height: 8),
            _CopyableValue(
              key: const Key('wifi_ssid'),
              label: 'Network',
              value: access.ssid,
            ),
            if (access.password.isNotEmpty)
              _CopyableValue(
                key: const Key('wifi_password'),
                label: 'Password',
                value: access.password,
              ),
            const SizedBox(height: 8),
            for (final (i, step) in steps.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('${i + 1}.', style: text.bodyMedium),
                    ),
                    Expanded(child: Text(step, style: text.bodyMedium)),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('open_wifi_settings'),
                onPressed: onOpenSettings,
                icon: const Icon(Icons.wifi),
                label: const Text('Open Wi-Fi settings'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Network: CamTrap-A1B2" with a copy button.
class _CopyableValue extends StatelessWidget {
  const _CopyableValue({super.key, required this.label, required this.value});

  final String label;
  final String value;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: value));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label copied')));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        SizedBox(width: 88, child: Text(label, style: text.bodyMedium)),
        Expanded(
          // Selectable too, for phones where the copy button isn't enough.
          child: SelectableText(value, style: text.titleMedium),
        ),
        IconButton(
          icon: const Icon(Icons.copy),
          tooltip: 'Copy ${label.toLowerCase()}',
          onPressed: () => _copy(context),
        ),
      ],
    );
  }
}
