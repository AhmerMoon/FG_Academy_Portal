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

  Future<void> _chooseImage() async {
    try {
      final image = await pickTimetableImage();
      if (image != null) await _confirmAndPublish(image);
    } catch (error) {
      _message(_friendlyImageError(error), error: true);
    }
  }

  Future<void> _pasteImage() async {
    try {
      final image = await pasteTimetableImage();
      if (image != null) await _confirmAndPublish(image);
    } catch (error) {
      _message(_friendlyImageError(error), error: true);
    }
  }

  Future<void> _publishDefault() async {
    final bytes = await _defaultBytes();
    await _confirmAndPublish(
      TimetableImage(
        bytes: bytes,
        fileName: 'timetable.jpeg',
        mimeType: 'image/jpeg',
      ),
      defaultImage: true,
    );
  }

  Future<void> _confirmAndPublish(
    TimetableImage image, {
    bool defaultImage = false,
  }) async {
    final validation = TimetableImage.validate(image);
    if (validation != null) {
      _message(validation, error: true);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          defaultImage ? Icons.publish_rounded : Icons.update_rounded,
          color: AppTheme.fgNavyBlue,
        ),
        title: Text(
          defaultImage ? 'Publish default timetable?' : 'Update timetable?',
        ),
        content: Text(
          defaultImage
              ? 'The timetable bundled with this app will become the shared timetable for all teachers.'
              : 'This will replace the current shared timetable for all teachers immediately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(defaultImage ? 'Publish' : 'Update'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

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

  String _friendlyImageError(Object error) {
    final message = error.toString();
    if (message.contains('clipboard') || message.contains('permission')) {
      return 'Clipboard image could not be read. Allow paste access or use Choose Image.';
    }
    return message.replaceFirst('Invalid argument(s): ', '');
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
                if (widget.isAdmin) _adminCard(),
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
        Container(
          color: AppTheme.surfaceSoft,
          constraints: const BoxConstraints(minHeight: 300),
          child: InteractiveViewer(
            minScale: 0.7,
            maxScale: 5,
            child: Center(
              child: Image.memory(
                bytes,
                gaplessPlayback: true,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(28),
                  child: Text('This timetable image could not be previewed.'),
                ),
              ),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(10),
          child: Text(
            'Pinch or scroll to zoom. Pull down to refresh the latest image.',
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 11.5),
          ),
        ),
      ],
    ),
  );

  Widget _adminCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.admin_panel_settings_outlined,
                color: AppTheme.fgNavyBlue,
              ),
              SizedBox(width: 8),
              Text(
                'Admin controls',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 7),
          const Text(
            'Upload a PNG, JPG or JPEG up to 8 MB. The new image replaces the old one for everyone.',
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 13),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              FilledButton.icon(
                onPressed: _saving ? null : _chooseImage,
                icon: const Icon(Icons.upload_file_rounded),
                label: const Text('Choose Image'),
              ),
              if (timetableClipboardAvailable)
                OutlinedButton.icon(
                  onPressed: _saving ? null : _pasteImage,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: const Text('Paste Image'),
                ),
              if ((_snapshot?.version ?? 0) == 0)
                TextButton.icon(
                  onPressed: _saving ? null : _publishDefault,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Publish Default'),
                ),
            ],
          ),
          if (_saving) ...[
            const SizedBox(height: 14),
            const LinearProgressIndicator(),
          ],
          const SizedBox(height: 8),
          Text(
            timetableClipboardAvailable
                ? 'PC/web: copy cells as picture in Excel, then use Paste Image. Phone: use Choose Image from Photos or Files.'
                : 'Use Choose Image from Photos or Files. For clipboard paste, open the portal on a PC web browser.',
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    ),
  );
}
