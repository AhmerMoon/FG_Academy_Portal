import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../app_theme.dart';
import '../models/timetable_image.dart';
import '../services/timetable_service.dart';
import '../utils/dashboard_section_header.dart';
import '../utils/timetable_image_picker.dart';

class TimetableScreen extends StatefulWidget {
  final bool isAdmin;

  const TimetableScreen({super.key, required this.isAdmin});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  final _service = TimetableService();
  Uint8List? _imageBytes;
  TimetableSnapshot? _snapshot;
  bool _loading = true;
  bool _saving = false;
  String? _noticeText;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Uint8List> _defaultBytes() async {
    final data = await rootBundle.load('assets/images/timetable.jpeg');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final snapshot = await _service.fetchSnapshot();
      Uint8List bytes;
      if (snapshot != null && snapshot.version > 0) {
        try {
          bytes = await _service.download(snapshot.filePath);
        } catch (_) {
          bytes = await _defaultBytes();
        }
      } else {
        bytes = await _defaultBytes();
      }
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _imageBytes = bytes;
        _loading = false;
        _noticeText = snapshot?.version == 0 || snapshot == null
            ? 'Showing the built-in timetable. It will be published automatically after the one-time setup.'
            : null;
      });
      // First admin opening after the SQL setup publishes the bundled timetable
      // once, so teachers immediately receive the supplied default image.
      if (widget.isAdmin && snapshot == null) {
        unawaited(_seedBundledTimetable());
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _imageBytes = null;
        _loading = false;
        _noticeText = 'Could not load timetable. Check connection and retry.';
      });
    }
  }

  Future<void> _seedBundledTimetable() async {
    try {
      final bytes = await _defaultBytes();
      await _service.publish(
        TimetableImage(
          bytes: bytes,
          fileName: 'timetable.jpeg',
          mimeType: 'image/jpeg',
        ),
      );
      if (mounted) await _load();
    } catch (_) {
      // The visible bundled image remains usable; the admin can retry using
      // Publish Default after the one-time SQL setup is completed.
    }
  }

  Future<void> _openChangeDialog() async {
    final image = await showDialog<TimetableImage>(
      context: context,
      builder: (_) => const _TimetableChangeDialog(),
    );
    if (image != null && mounted) await _publish(image);
  }

  Future<void> _publish(TimetableImage image) async {
    final validation = TimetableImage.validate(image);
    if (validation != null) {
      _message(validation, error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.publish(image);
      await _load();
      if (mounted) _message('Timetable updated for all teachers.');
    } catch (error) {
      if (mounted) {
        _message(
          'Could not publish timetable. Run the timetable Supabase query once, then try again.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    final bytes = _imageBytes;
    if (bytes == null) return;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType:
                  _snapshot?.fileName.toLowerCase().endsWith('.png') == true
                  ? 'image/png'
                  : 'image/jpeg',
              name: _snapshot?.fileName ?? 'timetable.jpeg',
            ),
          ],
          subject: 'Academy Timetable',
          text: 'Latest Academy Timetable',
          downloadFallbackEnabled: true,
        ),
      );
    } catch (_) {
      if (mounted) _message('Could not share timetable.', error: true);
    }
  }

  void _message(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.danger : AppTheme.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final bytes = _imageBytes;
    return Column(
      children: [
        const DashboardSectionHeader(
          title: 'Timetable',
          subtitle: 'Latest academy class timetable',
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (_noticeText != null) _noticeCard(_noticeText!),
                if (bytes != null) _previewCard(bytes),
                if (widget.isAdmin && bytes != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _openChangeDialog,
                        icon: const Icon(Icons.edit_calendar_rounded),
                        label: Text(_saving ? 'Saving…' : 'Change Timetable'),
                      ),
                    ),
                  ),
                if (bytes == null)
                  Center(
                    child: TextButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _noticeCard(String text) => Card(
    color: AppTheme.goldSoft,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, color: AppTheme.goldDark),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    ),
  );

  Widget _previewCard(Uint8List bytes) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 10, 10),
          child: Row(
            children: [
              const Icon(
                Icons.calendar_view_week_rounded,
                color: AppTheme.fgNavyBlue,
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'Current Timetable',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Share image',
                onPressed: _share,
                icon: const Icon(Icons.share_outlined),
              ),
            ],
          ),
        ),
        if (_snapshot?.updatedAt != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Last updated: ${DateFormat('d MMM yyyy, h:mm a').format(_snapshot!.updatedAt!.toLocal())}',
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ),
          ),
        InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _TimetablePreviewScreen(
                bytes: bytes,
                fileName: _snapshot?.fileName ?? 'timetable.jpeg',
              ),
            ),
          ),
          child: Container(
            color: AppTheme.surfaceSoft,
            constraints: const BoxConstraints(minHeight: 260, maxHeight: 460),
            alignment: Alignment.center,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Image.memory(
                  bytes,
                  gaplessPlayback: true,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Padding(
                    padding: EdgeInsets.all(28),
                    child: Text('This timetable image could not be previewed.'),
                  ),
                ),
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.zoom_in_rounded,
                          color: Colors.white,
                          size: 17,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Tap to preview',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _TimetablePreviewScreen extends StatelessWidget {
  final Uint8List bytes;
  final String fileName;

  const _TimetablePreviewScreen({required this.bytes, required this.fileName});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Timetable Preview'),
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(24),
        child: Padding(
          padding: EdgeInsets.only(bottom: 7),
          child: Text(
            'Pinch or scroll to zoom • Use back to return',
            style: TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ),
      ),
    ),
    body: ColoredBox(
      color: AppTheme.surfaceSoft,
      child: Center(
        child: InteractiveViewer(
          minScale: 0.7,
          maxScale: 5,
          child: Image.memory(
            bytes,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) =>
                const Text('This timetable image could not be previewed.'),
          ),
        ),
      ),
    ),
  );
}

class _TimetableChangeDialog extends StatefulWidget {
  const _TimetableChangeDialog();

  @override
  State<_TimetableChangeDialog> createState() => _TimetableChangeDialogState();
}

class _TimetableChangeDialogState extends State<_TimetableChangeDialog> {
  TimetableImage? _selected;
  bool _picking = false;
  String? _error;

  Future<void> _choose() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final image = await pickTimetableImage();
      if (mounted && image != null) setState(() => _selected = image);
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _paste() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final image = await pasteTimetableImage();
      if (mounted && image != null) setState(() => _selected = image);
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  String _errorText(Object error) {
    final message = error.toString();
    if (message.contains('clipboard') || message.contains('permission')) {
      return 'Clipboard image could not be read. Allow paste access or choose the image from Files.';
    }
    return message.replaceFirst('Invalid argument(s): ', '');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(Icons.edit_calendar_rounded, color: AppTheme.fgNavyBlue),
    title: const Text('Change Timetable'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select the new PNG, JPG or JPEG image first. It will not replace the current timetable until you press Save Changes.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _picking ? null : _choose,
                  icon: const Icon(Icons.upload_file_rounded),
                  label: const Text('Choose Image'),
                ),
                if (timetableClipboardAvailable)
                  OutlinedButton.icon(
                    onPressed: _picking ? null : _paste,
                    icon: const Icon(Icons.content_paste_rounded),
                    label: const Text('Paste Image'),
                  ),
              ],
            ),
            if (_picking) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppTheme.danger)),
            ],
            if (_selected != null) ...[
              const SizedBox(height: 16),
              const Text(
                'New image preview',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(maxHeight: 240),
                color: AppTheme.surfaceSoft,
                alignment: Alignment.center,
                child: Image.memory(_selected!.bytes, fit: BoxFit.contain),
              ),
              const SizedBox(height: 7),
              Text(
                _selected!.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              timetableClipboardAvailable
                  ? 'PC web: use Excel Copy as Picture, then press Paste Image. On phone, choose the screenshot from Photos or Files.'
                  : 'Choose the screenshot from Photos or Files. Clipboard paste is available in a PC web browser.',
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _picking ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: _picking || _selected == null
            ? null
            : () => Navigator.pop(context, _selected),
        icon: const Icon(Icons.save_rounded),
        label: const Text('Save Changes'),
      ),
    ],
  );
}
