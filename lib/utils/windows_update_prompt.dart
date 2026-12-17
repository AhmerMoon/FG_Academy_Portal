import 'package:flutter/material.dart';

import '../services/windows_update_service.dart';

class WindowsUpdatePrompt {
  WindowsUpdatePrompt._();
  static bool _busy = false;

  static bool get supported => WindowsUpdateService.supported;

  static Future<void> check(BuildContext context, {bool manual = false}) async {
    if (!supported || _busy) return;
    _busy = true;
    try {
      final update = await WindowsUpdateService().check();
      if (!context.mounted) return;
      if (update == null) {
        if (manual) _message(context, 'Already up to date.');
        return;
      }
      await _offer(context, update);
    } catch (error) {
      if (context.mounted && manual) {
        _message(
          context,
          'Could not check for updates. Check your connection and try again.',
        );
      }
    } finally {
      _busy = false;
    }
  }

  static void _message(BuildContext context, String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  static Future<void> _offer(
    BuildContext context,
    WindowsUpdateInfo update,
  ) async {
    final install = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Windows update available'),
        content: const Text(
          'Install the latest Academy Portal update now? Your Test Session papers and local files will stay in place.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Update Now'),
          ),
        ],
      ),
    );
    if (install != true || !context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _DownloadDialog(update: update),
    );
  }
}

class _DownloadDialog extends StatefulWidget {
  final WindowsUpdateInfo update;
  const _DownloadDialog({required this.update});

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  double progress = 0;
  String? error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      await WindowsUpdateService().install(widget.update, (value) {
        if (mounted) setState(() => progress = value.clamp(0, 1));
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Update could not be installed. Your current app is unchanged. Try again later.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(error == null ? 'Installing update' : 'Update failed'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          error ??
              'Downloading and checking the installer. The app will restart automatically.',
        ),
        if (error == null) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(value: progress == 0 ? null : progress),
          const SizedBox(height: 7),
          Text('${(progress * 100).round()}%'),
        ],
      ],
    ),
    actions: error == null
        ? null
        : [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
  );
}
