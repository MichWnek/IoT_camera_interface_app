import 'package:camera_trap_app/data/database/camera_database_repository.dart';
import 'package:flutter/material.dart';

typedef AddCameraCallback =
    Future<void> Function({required String name, required String bleMac});

/// Dialog for manually adding a camera trap by name and BLE address.
class AddCameraDialog extends StatefulWidget {
  const AddCameraDialog({super.key, required this.onAdd});

  final AddCameraCallback onAdd;

  @override
  State<AddCameraDialog> createState() => _AddCameraDialogState();
}

class _AddCameraDialogState extends State<AddCameraDialog> {
  static final _macPattern = RegExp(
    r'^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$',
  );
  static final _uuidPattern = RegExp(
    r'^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$',
  );

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _macController = TextEditingController();

  bool _saving = false;
  String? _macError;
  String? _submitError;

  @override
  void dispose() {
    _nameController.dispose();
    _macController.dispose();
    super.dispose();
  }

  static bool _isValidBleAddress(String value) {
    final trimmed = value.trim();
    return _macPattern.hasMatch(trimmed) || _uuidPattern.hasMatch(trimmed);
  }

  Future<void> _submit() async {
    setState(() {
      _macError = null;
      _submitError = null;
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);
    try {
      await widget.onAdd(
        name: _nameController.text.trim(),
        bleMac: _macController.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on DuplicateBleMacException {
      if (mounted) {
        setState(() {
          _macError = 'This camera is already added';
          _saving = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitError = 'Could not add camera';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const Text('Add camera'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('camera_name_field'),
                controller: _nameController,
                enabled: !_saving,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'e.g. North Clearing',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a camera name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('camera_mac_field'),
                controller: _macController,
                enabled: !_saving,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  if (_macError != null || _submitError != null) {
                    setState(() {
                      _macError = null;
                      _submitError = null;
                    });
                  }
                },
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'BLE MAC address',
                  hintText: '00:11:22:33:44:01',
                  errorText: _macError,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a BLE MAC address';
                  }
                  if (!_isValidBleAddress(value)) {
                    return 'Use format AA:BB:CC:DD:EE:FF or UUID';
                  }
                  return null;
                },
              ),
              if (_submitError != null) ...[
                const SizedBox(height: 12),
                Text(_submitError!, style: TextStyle(color: colors.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('cancel_add_camera_button'),
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('confirm_add_camera_button'),
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'Adding…' : 'Add'),
        ),
      ],
    );
  }
}
