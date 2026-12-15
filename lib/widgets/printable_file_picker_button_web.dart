import 'dart:js_interop';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../utils/printable_file_actions_web.dart';

/// A real file input receives the tap, so older mobile browsers do not have to
/// accept a JavaScript click on a hidden input before opening their Files app.
class PrintableFilePickerButton extends StatefulWidget {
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
  State<PrintableFilePickerButton> createState() =>
      _PrintableFilePickerButtonState();
}

class _PrintableFilePickerButtonState extends State<PrintableFilePickerButton> {
  web.HTMLInputElement? _input;
  bool _alternatePickerOpen = false;

  @override
  void didUpdateWidget(covariant PrintableFilePickerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _input?.disabled = !widget.enabled;
  }

  void _configureInput(Object element) {
    final input = element as web.HTMLInputElement;
    _input = input;
    input
      ..type = 'file'
      ..disabled = !widget.enabled;
    // Old Android document providers can fail to open for mixed MIME filters.
    // The form validates PDF/Word after selection instead.
    input.dataset['printablePicker'] = 'true';
    input.style
      ..width = '100%'
      ..height = '100%'
      ..opacity = '0.01'
      ..cursor = 'pointer';
    input.addEventListener(
      'change',
      ((web.Event _) {
        final file = input.files?.item(0);
        if (file != null) {
          _readSelection(file).whenComplete(() {
            // Reset after reading; older Android providers can lose the file
            // when the input is cleared or detached immediately on selection.
            input.value = '';
          });
        }
      }).toJS,
    );
  }

  Future<void> _pickAlternate() async {
    if (_alternatePickerOpen || !widget.enabled) return;
    _alternatePickerOpen = true;
    try {
      // Keep this call inside the user's tap. Some mobile browsers reject a
      // file chooser launched after an awaited operation.
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file == null || !mounted) return;
      widget.onBusyChanged(true);
      await widget.onPicked(file);
    } catch (error) {
      if (mounted) widget.onError(error);
    } finally {
      _alternatePickerOpen = false;
      if (mounted) widget.onBusyChanged(false);
    }
  }

  Future<void> _readSelection(web.File file) async {
    widget.onBusyChanged(true);
    try {
      await widget.onPicked(await readPrintableWebFile(file));
    } catch (error) {
      if (mounted) widget.onError(error);
    } finally {
      if (mounted) widget.onBusyChanged(false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Stack(
        children: [
          OutlinedButton.icon(
            onPressed: widget.enabled ? _pickAlternate : null,
            icon: const Icon(Icons.attach_file_rounded),
            label: Text(widget.label),
          ),
          Positioned.fill(
            child: HtmlElementView.fromTagName(
              tagName: 'input',
              onElementCreated: _configureInput,
            ),
          ),
        ],
      ),
      TextButton(
        onPressed: widget.enabled ? _pickAlternate : null,
        child: const Text('Files not opening? Try alternate picker'),
      ),
    ],
  );
}
