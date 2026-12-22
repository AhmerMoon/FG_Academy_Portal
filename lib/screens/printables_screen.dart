import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_theme.dart';
import '../models/printable_request.dart';
import '../services/auth_service.dart';
import '../services/docx_space_saver.dart';
import '../services/printables_service.dart';
import '../utils/dashboard_section_header.dart';
import '../utils/error_state_view.dart';
import '../utils/printable_file_actions.dart';
import '../utils/word_print_tab.dart';
import '../widgets/printable_file_picker_button.dart';

String _printableError(Object error) {
  if (error is PostgrestException) {
    if (error.code == 'PGRST202' ||
        error.code == 'PGRST205' ||
        error.code == '42P01') {
      return 'Printables setup is not available yet. Please contact the administrator.';
    }
    if (error.code == 'P0001') return error.message;
    return 'Could not save request (${error.code ?? 'server'}): ${error.message}';
  }
  if (error is StorageException) {
    if (error.statusCode == '401') {
      return 'Your session expired. Sign in again and retry.';
    }
    if (error.statusCode == '403') {
      return 'File access denied (403). Contact the administrator.';
    }
    if (error.statusCode == '413') {
      return 'The selected file exceeds the upload size limit.';
    }
    final message = error.message.length > 200
        ? error.message.substring(0, 200)
        : error.message;
    return 'File upload failed (${error.statusCode ?? 'connection'}): $message';
  }
  if (error is AuthException) return 'Please sign in again: ${error.message}';
  if (error is ArgumentError) return error.message.toString();
  if (error is StateError) return error.message;
  return 'Could not complete the request. Check your connection and try again.';
}

class PrintablesScreen extends StatefulWidget {
  final bool isAdmin;
  final PrintablesService? service;
  final VoidCallback? onChanged;
  const PrintablesScreen({
    super.key,
    required this.isAdmin,
    this.service,
    this.onChanged,
  });

  @override
  State<PrintablesScreen> createState() => _PrintablesScreenState();
}

class _PrintablesScreenState extends State<PrintablesScreen>
    with WidgetsBindingObserver {
  late final PrintablesService _service;
  final _search = TextEditingController();
  List<PrintableRequest> _requests = [];
  Map<String, int> _recommendedPrints = {};
  final _busy = <String>{};
  Timer? _timer;
  bool _loading = true;
  bool _refreshing = false;
  bool _openingForm = false;
  bool _deletingAll = false;
  bool _savingAll = false;
  String? _error;
  String _filter = 'all';
  String _subjectFilter = 'all';
  String _dayFilter = 'all';

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? PrintablesService();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final rows = await _service.fetchRequests();
      Map<String, int> recommendations = {};
      if (widget.isAdmin) {
        try {
          recommendations = await _service.recommendedPrints(rows);
        } catch (_) {
          // The request list remains usable if attendance cannot be loaded.
        }
      }
      if (!mounted) return;
      setState(() {
        _requests = rows;
        _recommendedPrints = recommendations;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _printableError(error);
      });
    } finally {
      _refreshing = false;
    }
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  List<String> _downloadFolders(PrintableRequest request) {
    final level = RegExp(r'9|10|11|12').firstMatch(request.batchName)?.group(0);
    return <String>[
      'Test Session',
      level ?? request.batchName,
      AuthService.subjectLabel(request.subjectCode),
    ];
  }

  bool get _canSaveAllOnWindows =>
      widget.isAdmin &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.windows;

  Future<void> _saveAllToQuestionBank() async {
    if (_savingAll) return;
    final requests = _requests.where((request) => !request.isExpired).toList();
    if (requests.isEmpty) {
      _message('There are no active printables to save.');
      return;
    }
    setState(() => _savingAll = true);
    var saved = 0;
    var alreadySaved = 0;
    var failed = 0;
    try {
      await ensureTestSessionDirectories();
      for (final request in requests) {
        try {
          final bytes = await _service.download(request);
          final added = await savePrintableIfMissing(
            bytes,
            request.localFileName,
            printableMimeType(request.fileName),
            folders: _downloadFolders(request),
            replaceIfDifferent: request.hasFinalPaper,
          );
          if (added) {
            saved++;
          } else {
            alreadySaved++;
          }
        } catch (_) {
          failed++;
        }
      }
      if (!mounted) return;
      _message(
        'Question bank ready: $saved new file(s) saved, $alreadySaved already present${failed > 0 ? ', $failed failed' : ''}.',
      );
    } finally {
      if (mounted) setState(() => _savingAll = false);
    }
  }

  Future<void> _newRequest([PrintableRequest? editing]) async {
    if (_openingForm) return;
    setState(() => _openingForm = true);
    try {
      final choices = await _service.fetchChoices();
      if (!mounted) return;
      if (choices.isEmpty) {
        _message(
          'No assigned classes and subjects are available. Contact the administrator.',
        );
        return;
      }
      setState(() => _openingForm = false);
      var cleanupComplete = true;
      final submitted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _SubmissionDialog(
          service: _service,
          choices: choices,
          editing: editing,
          onCleanupPending: () => cleanupComplete = false,
        ),
      );
      if (submitted == true) {
        widget.onChanged?.call();
        _message(
          editing == null
              ? 'Printable submitted. The administrator can now see your request.'
              : cleanupComplete
              ? 'Printable updated and marked Pending.'
              : 'Printable updated. Old file removal failed; admin can retry Delete All.',
        );
        await _load();
      }
    } catch (error) {
      _message(_printableError(error));
    } finally {
      if (mounted) setState(() => _openingForm = false);
    }
  }

  Future<void> _delete({PrintableRequest? request}) async {
    final all = request == null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(all ? 'Delete all printables?' : 'Delete printable?'),
        content: Text(
          all
              ? 'All submitted printables and their files will be permanently deleted, including those outside your current filter.'
              : '${request.title}\n\nThe request and its file will be permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            child: Text(all ? 'Delete all' : 'Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      if (all) {
        _deletingAll = true;
      } else {
        _busy.add(request.id);
      }
    });
    try {
      final count = await _service.deleteRequests(
        requestId: request?.id,
        all: all,
      );
      _message('$count printable(s) deleted with their files.');
    } catch (error) {
      _message('${_printableError(error)} Delete can be retried safely.');
    } finally {
      if (mounted) {
        widget.onChanged?.call();
        setState(() {
          _deletingAll = false;
          _busy.remove(request?.id);
        });
        await _load();
      }
    }
  }

  Future<void> _action(PrintableRequest request, String action) async {
    setState(() => _busy.add(request.id));
    try {
      if (action == 'status') {
        await _service.setPrinted(request, !request.isPrinted);
        widget.onChanged?.call();
        await _load();
      } else {
        final bytes = action == 'original'
            ? await _service.downloadOriginal(request)
            : await _service.download(request);
        if (!mounted) return;
        if (action == 'original') {
          await savePrintable(
            bytes,
            request.originalFileName,
            printableMimeType(request.originalFileName),
            folders: [
              'Test Session',
              'Original Backups',
              ..._downloadFolders(request).skip(1),
            ],
          );
          _message('Original backup saved.');
        } else if (action == 'download') {
          final saved = await savePrintable(
            bytes,
            request.localFileName,
            printableMimeType(request.fileName),
            folders: _downloadFolders(request),
          );
          if (saved) {
            final opensOnWindows =
                !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
            if (opensOnWindows) {
              await openPrintableWord(
                bytes,
                request.localFileName,
                printableMimeType(request.fileName),
                folders: _downloadFolders(request),
              );
            }
            _message(
              kIsWeb
                  ? 'Download started.'
                  : opensOnWindows
                  ? 'File saved in Test Session folder and opened.'
                  : 'File saved in the Test Session folder.',
            );
          }
        } else if (action == 'word' && request.isPdf) {
          await openPrintablePdfInWord(
            bytes,
            request.fileName,
            folders: _downloadFolders(request),
          );
          _message(
            'PDF saved in Test Session and opened in Word. Review the converted document before printing.',
          );
        } else if (request.isPdf) {
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
            await savePrintable(
              bytes,
              request.fileName,
              printableMimeType(request.fileName),
              folders: _downloadFolders(request),
            );
            if (!mounted) return;
          }
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _PrintablePdfPreview(
                request: request,
                bytes: bytes,
                isAdmin: widget.isAdmin,
              ),
            ),
          );
        } else if (request.hasFinalPaper) {
          await openPrintableWord(
            bytes,
            request.localFileName,
            printableMimeType(request.fileName),
            folders: _downloadFolders(request),
          );
          _message('Final paper opened without further compression.');
        } else {
          final isDocx = printableExtension(request.fileName) == 'docx';
          if (isDocx) {
            final compacted = await compactDocx(bytes, request.fileName);
            await openPrintableWord(
              compacted.bytes,
              request.localFileName,
              printableMimeType(request.localFileName),
              folders: _downloadFolders(request),
            );
            _message(
              compacted.wasCompacted
                  ? 'Space-saved copy created from a ${compacted.detectedPages}-page paper: '
                        '${compacted.optionGroupsCompacted} option group(s) arranged, '
                        '${compacted.blankLinesRemoved} extra blank line(s) removed'
                        '${compacted.inkOptimized ? '; color fills were changed to white and text to black' : ''}. '
                        'Saved and opened in Word; review before printing ${request.copies} copies.'
                  : compacted.inkOptimized
                  ? 'This one-page paper was made print-ready: color fills were changed to white and text to black. Saved and opened in Word.'
                  : 'This paper is already detected as one page, so it was saved and opened unchanged.',
            );
          } else {
            await openPrintableWord(
              bytes,
              request.fileName,
              printableMimeType(request.fileName),
              folders: _downloadFolders(request),
            );
            _message(
              'Legacy DOC saved and opened unchanged. Save it as DOCX in Word to use automatic space saving.',
            );
          }
        }
      }
    } catch (error) {
      _message(_printableError(error));
    } finally {
      if (mounted) setState(() => _busy.remove(request.id));
    }
  }

  Future<void> _uploadFinalPaper(PrintableRequest request) async {
    if (_busy.contains(request.id)) return;
    try {
      final file = await pickSavedPrintable(
        request.localFileName,
        folders: _downloadFolders(request),
      );
      if (file == null || !mounted) return;
      final bytes = file.bytes;
      final error = validatePrintableFile(file.name, bytes.length);
      if (error != null) throw ArgumentError(error);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Use this as the final paper?'),
          content: Text(
            '${file.name}\n\nAll devices will download this copy. '
            'The original stays available as a backup.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Upload final paper'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _busy.add(request.id));
      await _service.uploadFinalPaper(
        request,
        fileName: file.name,
        bytes: bytes,
      );
      await _load();
      _message('Final paper ready on all devices. Original backup kept.');
    } catch (error) {
      _message(_printableError(error));
    } finally {
      if (mounted) setState(() => _busy.remove(request.id));
    }
  }

  Future<void> _directPrintPdf(PrintableRequest request) async {
    setState(() => _busy.add(request.id));
    try {
      final bytes = await _service.download(request);
      await Printing.layoutPdf(
        name: request.fileName,
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      _message(_printableError(error));
    } finally {
      if (mounted) setState(() => _busy.remove(request.id));
    }
  }

  Future<void> _directPrintWord(PrintableRequest request) async {
    // Open the browser tab during the tap; iPhone blocks tabs opened after an await.
    final tab = kIsWeb ? openWordPrintTab() : null;
    if (kIsWeb && tab == null) {
      _message('Allow pop-ups for this app, then try Print Word again.');
      return;
    }
    setState(() => _busy.add(request.id));
    try {
      final signed = await _service.signedPrintUrl(request);
      final base = kIsWeb
          ? Uri.base.resolve('word_print.html')
          : Uri.parse('https://academy-portal-moon.vercel.app/word_print.html');
      final printPage = base.replace(queryParameters: {'src': signed});
      if (tab != null) {
        navigateWordPrintTab(tab, printPage);
      } else if (!await launchUrl(
        printPage,
        mode: LaunchMode.externalApplication,
      )) {
        throw StateError('Could not open the Word print preview.');
      }
    } catch (error) {
      _message(_printableError(error));
    } finally {
      if (mounted) setState(() => _busy.remove(request.id));
    }
  }

  int _daysUntil(PrintableRequest request) {
    return request.testDate.difference(pakistanToday()).inDays;
  }

  DateTime _nextPrintingDate() {
    final today = pakistanToday();
    return today.weekday == DateTime.saturday
        ? today.add(const Duration(days: 2))
        : today.add(const Duration(days: 1));
  }

  bool _needsPrintingNow(PrintableRequest request) {
    return (_beforePrintCutoff &&
            DateUtils.isSameDay(request.testDate, pakistanToday())) ||
        DateUtils.isSameDay(request.testDate, _nextPrintingDate());
  }

  bool get _beforePrintCutoff =>
      DateTime.now().toUtc().add(const Duration(hours: 5)).hour < 17;

  int _urgencyRank(PrintableRequest request) {
    final days = _daysUntil(request);
    if (days == 0 && _beforePrintCutoff) return 0;
    if (DateUtils.isSameDay(request.testDate, _nextPrintingDate())) return 1;
    if (days > 0) return 2;
    if (days == 0) return 3;
    return 4;
  }

  bool _matchesDay(PrintableRequest request) {
    if (_dayFilter == 'all') return true;
    final today = pakistanToday();
    final date = _dayFilter == 'yesterday'
        ? today.subtract(const Duration(days: 1))
        : _dayFilter == 'today'
        ? today
        : _nextPrintingDate();
    return DateUtils.isSameDay(request.testDate, date);
  }

  List<PrintableRequest> _sortForQueue(List<PrintableRequest> requests) {
    final sorted = [...requests];
    sorted.sort((left, right) {
      final urgency = _urgencyRank(left).compareTo(_urgencyRank(right));
      if (urgency != 0) return urgency;
      final date = left.testDate.compareTo(right.testDate);
      if (date != 0) return date;
      final printed = (left.isPrinted ? 1 : 0).compareTo(
        right.isPrinted ? 1 : 0,
      );
      if (printed != 0) return printed;
      final leftNumber = printableTestNumber(left.fileName) ?? 9999;
      final rightNumber = printableTestNumber(right.fileName) ?? 9999;
      final number = leftNumber.compareTo(rightNumber);
      if (number != 0) return number;
      final subject = AuthService.subjectLabel(
        left.subjectCode,
      ).compareTo(AuthService.subjectLabel(right.subjectCode));
      if (subject != 0) return subject;
      return left.teacherName.compareTo(right.teacherName);
    });
    return sorted;
  }

  String _dateHeading(PrintableRequest request) {
    final days = _daysUntil(request);
    final date = DateFormat('EEE, dd MMM').format(request.testDate);
    if (DateUtils.isSameDay(request.testDate, _nextPrintingDate()) &&
        pakistanToday().weekday == DateTime.saturday) {
      return 'MONDAY - $date';
    }
    if (days == 0) return 'TODAY • $date';
    if (days == 1) return 'TOMORROW • $date';
    if (days < 0) return 'PAST TEST • $date';
    return date;
  }

  Widget _dateSectionHeader(List<PrintableRequest> requests) {
    final first = requests.first;
    final urgent = _needsPrintingNow(first);
    final copies = requests.fold<int>(
      0,
      (sum, request) => sum + request.copies,
    );
    final pending = requests.where((request) => !request.isPrinted).length;
    final color = urgent ? AppTheme.danger : AppTheme.fgNavyBlue;
    return Container(
      margin: const EdgeInsets.fromLTRB(2, 14, 2, 7),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: urgent ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        children: [
          Icon(
            urgent
                ? Icons.notification_important_outlined
                : Icons.event_note_outlined,
            color: color,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _dateHeading(first),
              style: TextStyle(fontWeight: FontWeight.w900, color: color),
            ),
          ),
          Text(
            '$pending pending • $copies copies',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _requestGrid(List<PrintableRequest> requests) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = requests.length == 1
            ? 1
            : constraints.maxWidth >= 1020
            ? 3
            : constraints.maxWidth >= 650
            ? 2
            : 1;
        final width = (constraints.maxWidth - (columns - 1) * 9) / columns;
        return Wrap(
          spacing: 9,
          runSpacing: 9,
          children: [
            for (final request in requests)
              SizedBox(width: width, child: _requestCard(request)),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final active = _requests.where((r) => !r.isExpired).toList();
    final visible = active
        .where(
          (r) =>
              (_filter == 'all' || r.status == _filter) &&
              (!widget.isAdmin || _matchesDay(r)) &&
              (_subjectFilter == 'all' || r.subjectCode == _subjectFilter) &&
              '${r.title} ${r.teacherName} ${r.batchName} ${AuthService.subjectLabel(r.subjectCode)} ${DateFormat('dd MMM yyyy').format(r.testDate)}'
                  .toLowerCase()
                  .contains(query),
        )
        .toList();
    final queue = widget.isAdmin ? _sortForQueue(visible) : visible;
    final grouped = <String, List<PrintableRequest>>{};
    if (widget.isAdmin) {
      for (final request in queue) {
        final key = DateFormat('yyyy-MM-dd').format(request.testDate);
        grouped.putIfAbsent(key, () => []).add(request);
      }
    }
    final subjects =
        active.map((request) => request.subjectCode).toSet().toList()..sort();
    final urgent = queue
        .where((request) => !request.isPrinted && _needsPrintingNow(request))
        .toList();
    return Column(
      children: [
        DashboardSectionHeader(
          title: 'Printables',
          subtitle: widget.isAdmin
              ? 'Test papers and print requests'
              : 'Submit test papers for printing',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_canSaveAllOnWindows)
                TextButton.icon(
                  onPressed: _savingAll ? null : _saveAllToQuestionBank,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: _savingAll
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_alt_rounded, color: Colors.white),
                  label: Text(_savingAll ? 'Saving…' : 'Save all'),
                ),
              IconButton(
                onPressed: _savingAll ? null : _load,
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Search printables',
                    prefixIcon: Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                ),
              ),
              if (!widget.isAdmin) ...[
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _openingForm ? null : _newRequest,
                  tooltip: 'Submit printable',
                  icon: _openingForm
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_rounded),
                ),
              ],
              if (widget.isAdmin)
                IconButton(
                  tooltip: 'Delete all printables',
                  onPressed: _deletingAll || _busy.isNotEmpty
                      ? null
                      : () => _delete(),
                  color: AppTheme.danger,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
            ],
          ),
        ),
        if (_deletingAll) const LinearProgressIndicator(),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final entry in {
                'all': 'All',
                'pending': 'Pending',
                'printed': 'Printed',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      '${entry.value} (${active.where((r) => entry.key == 'all' || r.status == entry.key).length})',
                    ),
                    selected: _filter == entry.key,
                    onSelected: (_) => setState(() => _filter = entry.key),
                  ),
                ),
            ],
          ),
        ),
        if (widget.isAdmin)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 7, 12, 0),
            child: Row(
              children: [
                for (final entry in {
                  'all': 'All dates',
                  'yesterday': 'Yesterday',
                  'today': 'Today',
                  'next': pakistanToday().weekday == DateTime.saturday
                      ? 'Monday'
                      : 'Tomorrow',
                }.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: ChoiceChip(
                      label: Text(entry.value),
                      selected: _dayFilter == entry.key,
                      onSelected: (_) => setState(() => _dayFilter = entry.key),
                    ),
                  ),
                if (active.length >= 5 && subjects.isNotEmpty)
                  PopupMenuButton<String>(
                    tooltip: 'Filter by subject',
                    initialValue: _subjectFilter,
                    onSelected: (value) =>
                        setState(() => _subjectFilter = value),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'all',
                        child: Text('All subjects'),
                      ),
                      for (final subject in subjects)
                        PopupMenuItem(
                          value: subject,
                          child: Text(AuthService.subjectLabel(subject)),
                        ),
                    ],
                    child: Chip(
                      avatar: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(
                        _subjectFilter == 'all'
                            ? 'Subject'
                            : AuthService.subjectLabel(_subjectFilter),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (widget.isAdmin && urgent.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Material(
              color: AppTheme.danger.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    const Icon(Icons.print_rounded, color: AppTheme.danger),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        '${urgent.length} paper(s) need printing ${urgent.any((request) => _daysUntil(request) == 0)
                            ? 'today'
                            : pakistanToday().weekday == DateTime.saturday
                            ? 'for Monday'
                            : 'for tomorrow'}.',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(14, 8, 14, 4),
          child: Text(
            'Files stay available through the day after the test (Pakistan time). PDF is recommended for direct printing.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? ErrorStateView(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: queue.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(36),
                          children: [
                            Column(
                              children: [
                                const Icon(
                                  Icons.print_outlined,
                                  size: 48,
                                  color: AppTheme.textSecondary,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  query.isNotEmpty || _filter != 'all'
                                      ? 'No matching requests.'
                                      : widget.isAdmin
                                      ? 'No print requests yet.'
                                      : 'Tap + to submit your first test paper.',
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ],
                        )
                      : ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(10, 0, 10, 24),
                          children: widget.isAdmin
                              ? [
                                  for (final requests in grouped.values) ...[
                                    _dateSectionHeader(requests),
                                    _requestGrid(requests),
                                  ],
                                ]
                              : [
                                  for (final request in queue)
                                    _requestCard(request),
                                ],
                        ),
                ),
        ),
      ],
    );
  }

  Widget _requestCard(PrintableRequest request) {
    final busy = _deletingAll || _busy.contains(request.id);
    final deleting = request.status == 'deleting';
    final testNumber = printableTestNumber(request.fileName);
    final compact = widget.isAdmin;
    final nativeWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final printDue =
        widget.isAdmin && !request.isPrinted && _needsPrintingNow(request);
    return Card(
      color: printDue ? AppTheme.danger.withValues(alpha: 0.055) : null,
      shape: printDue
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: AppTheme.danger, width: 1.2),
            )
          : null,
      child: Padding(
        padding: EdgeInsets.all(compact ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  request.isPdf
                      ? Icons.picture_as_pdf_outlined
                      : Icons.description_outlined,
                  color: printDue ? AppTheme.danger : AppTheme.fgNavyBlue,
                  size: 30,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        compact
                            ? '${AuthService.subjectLabel(request.subjectCode)}${testNumber == null ? '' : ' • Test $testNumber'}'
                            : request.title,
                        style: TextStyle(
                          fontSize: compact ? 15 : 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (compact)
                        Text(
                          request.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      Text(
                        '${request.batchName} · ${AuthService.subjectLabel(request.subjectCode)}',
                      ),
                      if (!compact)
                        Text(
                          request.teacherName,
                          style: const TextStyle(color: AppTheme.textSecondary),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Chip(
                  label: Text(
                    deleting
                        ? 'Delete pending'
                        : request.isPrinted
                        ? 'Printed'
                        : 'Pending',
                  ),
                  avatar: Icon(
                    request.isPrinted
                        ? Icons.check_circle_outline
                        : Icons.schedule,
                    size: 17,
                  ),
                ),
              ],
            ),
            SizedBox(height: compact ? 6 : 10),
            Wrap(
              spacing: 8,
              runSpacing: 3,
              children: [
                if (!compact)
                  Text(
                    'Test: ${DateFormat('EEE, dd MMM yyyy').format(request.testDate)}',
                  ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('${request.copies} copies'),
                  avatar: const Icon(Icons.print_outlined, size: 16),
                ),
                if (testNumber != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('Test $testNumber'),
                    avatar: const Icon(Icons.assignment_outlined, size: 16),
                  ),
                if (widget.isAdmin &&
                    _recommendedPrints.containsKey(request.id))
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.people_outline, size: 16),
                    label: Text('RP ${_recommendedPrints[request.id]}'),
                  ),
              ],
            ),
            if (request.notes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(request.notes),
              ),
            SizedBox(height: compact ? 5 : 8),
            Text(
              request.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.textSecondary,
              ),
            ),
            if (request.hasFinalPaper)
              const Chip(
                avatar: Icon(Icons.verified_outlined, size: 16),
                label: Text('Final paper ready'),
              ),
            if (!compact)
              Text(
                'Available until ${DateFormat('dd MMM yyyy, h:mm a').format(request.expiresAt.add(const Duration(hours: 5)).subtract(const Duration(minutes: 1)))} PKT',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
            SizedBox(height: compact ? 3 : 8),
            if (busy) const LinearProgressIndicator(),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (widget.isAdmin &&
                    request.isPdf &&
                    (kIsWeb ||
                        defaultTargetPlatform == TargetPlatform.iOS ||
                        defaultTargetPlatform == TargetPlatform.android))
                  TextButton.icon(
                    onPressed: busy ? null : () => _directPrintPdf(request),
                    icon: const Icon(Icons.print_rounded),
                    label: const Text('Direct print'),
                  ),
                if (widget.isAdmin &&
                    printableExtension(request.fileName) == 'docx' &&
                    (kIsWeb ||
                        defaultTargetPlatform == TargetPlatform.iOS ||
                        defaultTargetPlatform == TargetPlatform.android))
                  TextButton.icon(
                    onPressed: busy ? null : () => _directPrintWord(request),
                    icon: const Icon(Icons.print_rounded),
                    label: const Text('Print Word'),
                  ),
                TextButton.icon(
                  onPressed: busy || deleting
                      ? null
                      : () => _action(request, 'download'),
                  icon: const Icon(Icons.download_rounded),
                  label: Text(
                    request.isPdf && nativeWindows
                        ? 'Download / Open PDF'
                        : 'Download',
                  ),
                  style: compact
                      ? TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                ),
                TextButton.icon(
                  onPressed: busy || deleting
                      ? null
                      : () => _action(
                          request,
                          request.isPdf && nativeWindows ? 'word' : 'print',
                        ),
                  icon: Icon(
                    request.isPdf && nativeWindows
                        ? Icons.description_outlined
                        : Icons.print_outlined,
                  ),
                  label: Text(
                    request.isPdf
                        ? nativeWindows
                              ? 'Open in Word'
                              : 'Preview / Print'
                        : kIsWeb
                        ? printableExtension(request.fileName) == 'docx'
                              ? 'Compact / Download'
                              : 'Download to print'
                        : printableExtension(request.fileName) == 'docx'
                        ? 'Compact / Open in Word'
                        : 'Open in Word',
                  ),
                  style: compact
                      ? TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        )
                      : null,
                ),
                if (widget.isAdmin)
                  TextButton.icon(
                    onPressed: busy || deleting
                        ? null
                        : () => _uploadFinalPaper(request),
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(
                      request.hasFinalPaper
                          ? 'Replace final paper'
                          : 'Upload final paper',
                    ),
                  ),
                if (widget.isAdmin && request.hasFinalPaper)
                  TextButton.icon(
                    onPressed: busy || deleting
                        ? null
                        : () => _action(request, 'original'),
                    icon: const Icon(Icons.backup_outlined),
                    label: const Text('Original backup'),
                  ),
                if (widget.isAdmin)
                  TextButton.icon(
                    onPressed: busy || deleting
                        ? null
                        : () => _action(request, 'status'),
                    icon: Icon(
                      request.isPrinted
                          ? Icons.undo_rounded
                          : Icons.check_circle_outline,
                    ),
                    label: Text(
                      request.isPrinted ? 'Mark pending' : 'Mark printed',
                    ),
                    style: compact
                        ? TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          )
                        : null,
                  ),
                if (!widget.isAdmin && !request.hasFinalPaper)
                  TextButton.icon(
                    onPressed: busy || deleting
                        ? null
                        : () => _newRequest(request),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit'),
                  ),
                TextButton.icon(
                  onPressed: busy ? null : () => _delete(request: request),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.danger,
                    visualDensity: compact ? VisualDensity.compact : null,
                    tapTargetSize: compact
                        ? MaterialTapTargetSize.shrinkWrap
                        : null,
                  ),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(deleting ? 'Retry delete' : 'Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PrintablePdfPreview extends StatelessWidget {
  final PrintableRequest request;
  final Uint8List bytes;
  final bool isAdmin;
  const _PrintablePdfPreview({
    required this.request,
    required this.bytes,
    required this.isAdmin,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(request.title)),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'Requested: ${request.copies} copies. Set the copy count in the print dialog.'
            '${isAdmin ? ' After printing, return to the list and mark this request Printed.' : ''}',
          ),
        ),
        Expanded(
          child: PdfPreview(
            build: (_) async => bytes,
            pdfFileName: request.fileName,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
            dynamicLayout: false,
            allowSharing: false,
          ),
        ),
      ],
    ),
  );
}

class _SubmissionDialog extends StatefulWidget {
  final PrintablesService service;
  final List<Map<String, dynamic>> choices;
  final PrintableRequest? editing;
  final VoidCallback? onCleanupPending;
  const _SubmissionDialog({
    required this.service,
    required this.choices,
    this.editing,
    this.onCleanupPending,
  });

  @override
  State<_SubmissionDialog> createState() => _SubmissionDialogState();
}

class _SubmissionDialogState extends State<_SubmissionDialog> {
  final _form = GlobalKey<FormState>();
  final _copies = TextEditingController();
  int _choice = 0;
  DateTime? _date;
  Uint8List? _bytes;
  String? _fileName;
  String? _error;
  bool _submitting = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final request = widget.editing;
    if (request != null) {
      _copies.text = request.copies.toString();
      _date = request.testDate;
      _fileName = request.fileName;
      final classLevel = RegExp(r'\d+').firstMatch(request.batchName)?.group(0);
      final index = widget.choices.indexWhere(
        (choice) =>
            choice['subject_code'] == request.subjectCode &&
            RegExp(
                  r'\d+',
                ).firstMatch(choice['batch_name'] as String)?.group(0) ==
                classLevel,
      );
      if (index >= 0) _choice = index;
    } else {
      _applySuggestedCopies();
    }
  }

  @override
  void dispose() {
    _copies.dispose();
    super.dispose();
  }

  void _applySuggestedCopies() {
    final raw = widget.choices[_choice]['suggested_copies'];
    final copies = raw is num ? raw.toInt() : int.tryParse('$raw');
    _copies.text = copies != null && copies > 0 ? copies.toString() : '';
  }

  Future<void> _handlePickedFile(PlatformFile? file) async {
    if (file == null || !mounted) return;
    try {
      final size = await file.length();
      if (size == null) {
        throw StateError(
          'Could not read the selected file. Choose a local copy.',
        );
      }
      final error = validatePrintableFile(file.name, size);
      if (error != null) throw ArgumentError(error);
      final bytes = await file.readAsBytes();
      final bytesError = validatePrintableFile(file.name, bytes.length);
      if (bytesError != null) throw ArgumentError(bytesError);
      if (!mounted) return;
      setState(() {
        _fileName = file.name;
        _bytes = bytes;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _printableError(error));
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final testDate = _date;
    if (testDate == null ||
        (widget.editing == null && !testDate.isAfter(pakistanToday()))) {
      setState(() => _error = 'Select a future test date before submitting.');
      return;
    }
    if (_bytes == null && widget.editing == null) {
      setState(() => _error = 'Attach your test paper first.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final choice = widget.choices[_choice];
      if (widget.editing != null) {
        final cleaned = await widget.service.updateRequest(
          widget.editing!,
          batchId: choice['batch_id'] as String,
          subjectCode: choice['subject_code'] as String,
          testDate: testDate,
          copies: int.parse(_copies.text.trim()),
          fileName: _fileName!,
          bytes: _bytes,
          paperType: printablePaperTestSession,
        );
        if (!cleaned) widget.onCleanupPending?.call();
      } else {
        await widget.service.submit(
          batchId: choice['batch_id'] as String,
          subjectCode: choice['subject_code'] as String,
          title: _fileName!.length > 120
              ? _fileName!.substring(0, 120)
              : _fileName!,
          testDate: testDate,
          copies: int.parse(_copies.text.trim()),
          notes: '',
          fileName: _fileName!,
          paperType: printablePaperTestSession,
          bytes: _bytes!,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              '${_printableError(error)} If the connection dropped during submission, check your list before trying again.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_submitting,
    child: AlertDialog(
      title: Text(
        widget.editing == null ? 'Submit printable' : 'Edit printable',
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Subject'),
                  child: Text(
                    AuthService.subjectLabel(
                      widget.choices[_choice]['subject_code'] as String,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: _choice,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Class',
                    helperText:
                        'Both boys and girls; enter total copies below.',
                  ),
                  items: [
                    for (var i = 0; i < widget.choices.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          widget.choices[i]['batch_name'] as String,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _submitting
                      ? null
                      : (value) => setState(() {
                          _choice = value!;
                          if (widget.editing == null) _applySuggestedCopies();
                        }),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _submitting
                      ? null
                      : () async {
                          final today = pakistanToday();
                          final date = await showDatePicker(
                            context: context,
                            initialDate: _date != null && _date!.isAfter(today)
                                ? _date!
                                : today.add(const Duration(days: 1)),
                            firstDate: today.add(const Duration(days: 1)),
                            lastDate: today.add(const Duration(days: 366)),
                          );
                          if (date != null && mounted) {
                            setState(() => _date = date);
                          }
                        },
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(
                    _date == null
                        ? 'Select test date (required)'
                        : 'Test: ${DateFormat('EEE, dd MMM yyyy').format(_date!)}',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _copies,
                  enabled: !_submitting,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Number of copies',
                    helperText:
                        widget.choices[_choice]['copies_from_attendance'] ==
                            true
                        ? 'Yesterday’s present students for this subject + 2. You can edit this.'
                        : 'Class strength shown because yesterday’s attendance is unavailable.',
                  ),
                  validator: (value) {
                    final count = int.tryParse(value?.trim() ?? '');
                    return count == null || count < 1 || count > 5000
                        ? 'Enter 1 to 5000 copies.'
                        : null;
                  },
                ),
                const SizedBox(height: 8),
                PrintableFilePickerButton(
                  enabled: !_submitting && !_picking,
                  label: _picking
                      ? 'Reading file…'
                      : _fileName == null
                      ? 'Attach PDF / Word (max 20 MB)'
                      : 'Replace file',
                  onPicked: _handlePickedFile,
                  onError: (error) {
                    if (mounted) {
                      setState(() => _error = _printableError(error));
                    }
                  },
                  onBusyChanged: (busy) {
                    if (mounted) setState(() => _picking = busy);
                  },
                ),
                if (_fileName != null)
                  Text(
                    _fileName!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'PDF supports printing inside the app. Word files open in a compatible app for printing.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 8),
                Text(
                  _date == null
                      ? 'Select a test date to see when this file will be removed.'
                      : 'Available through ${DateFormat('dd MMM yyyy').format(printableExpiry(_date!).add(const Duration(hours: 5)).subtract(const Duration(days: 1)))}. Files are then automatically removed.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.danger),
                    ),
                  ),
                if (_submitting)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submitting || _picking ? null : _submit,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(
            _submitting
                ? 'Saving…'
                : widget.editing == null
                ? 'Submit'
                : 'Save changes',
          ),
        ),
      ],
    ),
  );
}
