import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../utils/printable_file_actions.dart';

class PrintableFilePickerButton extends StatelessWidget {
  final bool enabled;
  final String label;
  final Future<void> Function(PlatformFile?) onPicked;
  final ValueChanged<Object> onError;
  final ValueChanged<bool> onBusyChanged;

  const PrintableFilePickerButton({
    super.key,
    required this.enabled,
    required this.label,
    required this.onPicked,
    required this.onError,
    required this.onBusyChanged,
  });

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: enabled
        ? () async {
            onBusyChanged(true);
            try {
              await onPicked(await pickPrintableFile());
            } catch (error) {
              onError(error);
            } finally {
              onBusyChanged(false);
            }
          }
        : null,
    icon: const Icon(Icons.attach_file_rounded),
    label: Text(label),
  );
}
