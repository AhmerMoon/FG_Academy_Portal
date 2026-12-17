import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_theme.dart';
import '../../models/attendance_report_models.dart';
import '../../models/fee_models.dart';
import '../../services/attendance_report_service.dart';
import '../../services/attendance_report_publisher.dart';
import '../../services/student_creation_service.dart';
import '../../utils/attendance_archive_actions.dart';
import '../../utils/attendance_report_generator.dart';
import '../../utils/dashboard_section_header.dart';
import '../../utils/error_state_view.dart';
import '../../utils/list_sorting.dart';
import '../../widgets/academy_background.dart';
import '../../widgets/add_student_dialog.dart';
import '../../widgets/student_profile_link.dart';
import '../../widgets/student_tracking_badges.dart';
import '../attendance_report_preview_screen.dart';

class AdminAttendanceTab extends StatefulWidget {
  final Function(Widget screen)? onNavigate;
  final VoidCallback? onBack;

  const AdminAttendanceTab({super.key, this.onNavigate, this.onBack});

  @override
  State<AdminAttendanceTab> createState() => _AdminAttendanceTabState();
}

class _AdminAttendanceTabState extends State<AdminAttendanceTab> {
  final SupabaseClient supabase = Supabase.instance.client;

  List<dynamic> batches = [];
  bool isLoading = true;
  bool _generatingArchive = false;
  String? errorMessage;

  String get _today => DateTime.now().toIso8601String().split('T').first;

  @override
  void initState() {
    super.initState();
    fetchBatches();
  }

  Future<void> fetchBatches() async {
    try {
      final results = await Future.wait([
        supabase.from('batches').select('id, name, class_level'),
        supabase
            .from('students')
            .select('id, batch_id')
            .eq('is_archived', false),
        supabase
            .from('attendance')
            .select('batch_id, student_id, status')
            .eq('date', _today),
      ]);

      final batchRows = results[0];
      final studentRows = results[1];
      final attendanceRows = results[2];

      final activeIds = studentRows
          .map((student) => student['id'].toString())
          .toSet();

      final total = <String, int>{};
      final present = <String, int>{};
      final absent = <String, int>{};

      for (final student in studentRows) {
        final id = student['batch_id']?.toString();

        if (id == null) continue;
        total[id] = (total[id] ?? 0) + 1;
      }

      for (final row in attendanceRows) {
        final studentId = row['student_id']?.toString();

        if (!activeIds.contains(studentId)) continue;

        final batchId = row['batch_id']?.toString();
        if (batchId == null) continue;

        if (row['status'] == 'present') {
          present[batchId] = (present[batchId] ?? 0) + 1;
        } else if (row['status'] == 'absent') {
          absent[batchId] = (absent[batchId] ?? 0) + 1;
        }
      }

      final mapped = batchRows.map((batch) {
        final id = batch['id'].toString();
        final copy = Map<String, dynamic>.from(batch);

        copy['student_count'] = total[id] ?? 0;
        copy['present_count'] = present[id] ?? 0;
        copy['absent_count'] = absent[id] ?? 0;

        return copy;
      }).toList();

      if (!mounted) return;

      setState(() {
        batches = sortBatches(mapped);
        isLoading = false;
        errorMessage = null;
      });
    } catch (e) {
      debugPrint('Attendance dashboard error: $e');

      if (!mounted) return;

      setState(() {
        isLoading = false;
        errorMessage =
            'Unable to load attendance batches. '
            'Check your connection and try again.';
      });
    }
  }

  void _openAttendance(Map<String, dynamic> batch) {
    final id = batch['id'].toString();
    final name = batch['name']?.toString() ?? 'Batch';
    final classLevel = (batch['class_level'] as num?)?.toInt() ?? 0;

    if (widget.onNavigate != null && widget.onBack != null) {
      widget.onNavigate!(
        EditAttendanceScreen(
          batchId: id,
          batchName: name,
          classLevel: classLevel,
          initialDate: _today,
          onBack: () {
            widget.onBack!();
            if (mounted) fetchBatches();
          },
        ),
      );
      return;
    }

    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => EditAttendanceScreen(
              batchId: id,
              batchName: name,
              classLevel: classLevel,
              initialDate: _today,
            ),
          ),
        )
        .then((_) {
          if (mounted) fetchBatches();
        });
  }

  DateTime get _previousMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month - 1);
  }

  Future<void> _generatePreviousMonthArchive() async {
    if (_generatingArchive) return;
    setState(() => _generatingArchive = true);
    try {
      final month = _previousMonth;
      final service = AttendanceReportService();
      final reports = <MapEntry<AttendanceReportData, Uint8List>>[];
      for (final raw in batches) {
        final batch = Map<String, dynamic>.from(raw);
        final strength = (batch['student_count'] as num?)?.toInt() ?? 0;
        if (strength == 0) continue;
        final data = await service.loadBatchMonth(
          batchId: batch['id'].toString(),
          batchName: batch['name']?.toString() ?? 'Batch',
          month: month,
        );
        if (data.rows.isEmpty) continue;
        final png = await AttendanceReportGenerator.generatePng(data);
        reports.add(MapEntry(data, png));
      }
      final pdf = await AttendanceReportGenerator.generateCombinedPdf(reports);
      final label = DateFormat('MMMM_yyyy').format(month);
      final fileName = 'FGEIs_Attendance_$label.pdf';
      final savedAt = await saveAttendanceArchivePdf(pdf, fileName);
      if (!mounted) return;
      if (savedAt == null) {
        _message('Attendance archive was not saved.', error: true);
      } else {
        _message('Attendance archive saved: $savedAt');
      }
    } catch (error) {
      debugPrint('Attendance archive error: $error');
      if (mounted) {
        _message('Could not generate the attendance archive.', error: true);
      }
    } finally {
      if (mounted) setState(() => _generatingArchive = false);
    }
  }

  void _message(String value, {bool error = false}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
        backgroundColor: error ? AppTheme.danger : AppTheme.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (errorMessage != null) {
      return ErrorStateView(message: errorMessage!, onRetry: fetchBatches);
    }

    return RefreshIndicator(
      onRefresh: fetchBatches,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: DashboardSectionHeader(
              title: 'Attendance',
              subtitle: 'Today\'s batch strength and attendance overview',
            ),
          ),
          if (supportsAttendanceArchive)
            SliverToBoxAdapter(child: _buildArchiveCard()),
          if (batches.isEmpty)
            const SliverFillRemaining(
              child: Center(child: Text('No batches found.')),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.all(12),
              sliver: SliverList.builder(
                itemCount: batches.length,
                itemBuilder: (context, index) {
                  final batch = Map<String, dynamic>.from(batches[index]);

                  return _buildAttendanceBatchCard(batch);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAttendanceBatchCard(Map<String, dynamic> batch) {
    final total = (batch['student_count'] as num?)?.toInt() ?? 0;
    final present = (batch['present_count'] as num?)?.toInt() ?? 0;
    final absent = (batch['absent_count'] as num?)?.toInt() ?? 0;

    final unmarked = total - present - absent;
    final batchName = batch['name']?.toString() ?? 'Batch';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 620;

            final title = Row(
              children: [
                Container(
                  width: 47,
                  height: 47,
                  decoration: BoxDecoration(
                    color: AppTheme.fgNavyBlue.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.fact_check_outlined,
                    color: AppTheme.fgNavyBlue,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        batchName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Open attendance register',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.textSecondary,
                ),
              ],
            );

            final stats = Row(
              children: [
                Expanded(
                  child: _AttendanceBadge(
                    label: 'Total',
                    value: total,
                    color: AppTheme.info,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _AttendanceBadge(
                    label: 'Present',
                    value: present,
                    color: AppTheme.success,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _AttendanceBadge(
                    label: 'Absent',
                    value: absent,
                    color: AppTheme.danger,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _AttendanceBadge(
                    label: 'Unmarked',
                    value: unmarked < 0 ? 0 : unmarked,
                    color: AppTheme.warning,
                  ),
                ),
              ],
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _openAttendance(batch),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: compact
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              title,
                              const SizedBox(height: 12),
                              SizedBox(
                                width: constraints.maxWidth * 0.75,
                                child: stats,
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: title),
                              const SizedBox(width: 14),
                              SizedBox(width: 320, child: stats),
                            ],
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildArchiveCard() {
    final label = DateFormat('MMMM yyyy').format(_previousMonth);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Card(
        color: AppTheme.fgNavyBlue.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final content = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$label Attendance Archive',
                    style: const TextStyle(
                      color: AppTheme.fgNavyBlue,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Generate one printable PDF containing every active class before clearing previous-month attendance.',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              );
              final button = ElevatedButton.icon(
                onPressed: _generatingArchive
                    ? null
                    : _generatePreviousMonthArchive,
                icon: _generatingArchive
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined),
                label: Text(
                  _generatingArchive ? 'Generating…' : 'Generate Combined PDF',
                ),
              );
              if (constraints.maxWidth < 680) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [content, const SizedBox(height: 12), button],
                );
              }
              return Row(
                children: [
                  const Icon(
                    Icons.archive_outlined,
                    color: AppTheme.fgNavyBlue,
                    size: 32,
                  ),
                  const SizedBox(width: 13),
                  Expanded(child: content),
                  const SizedBox(width: 14),
                  button,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _AttendanceBadge extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _AttendanceBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$value',
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// ADMIN ATTENDANCE EDIT SCREEN
// ============================================================

class EditAttendanceScreen extends StatefulWidget {
  final String batchId;
  final String batchName;
  final String initialDate;
  final int classLevel;
  final VoidCallback? onBack;

  const EditAttendanceScreen({
    super.key,
    required this.batchId,
    required this.batchName,
    required this.initialDate,
    required this.classLevel,
    this.onBack,
  });

  @override
  State<EditAttendanceScreen> createState() => _EditAttendanceScreenState();
}

class _EditAttendanceScreenState extends State<EditAttendanceScreen> {
  final SupabaseClient supabase = Supabase.instance.client;

  List<dynamic> students = [];
  final Map<String, String> attendanceData = {};
  final Set<String> _persistedAttendanceIds = {};
  final Map<String, int> _priorAbsenceStreak = {};
  final Set<String> modifiedStudents = {};

  bool isLoading = true;
  bool isSaving = false;
  bool _isGeneratingReport = false;
  bool _isAddingStudent = false;
  String? errorMessage;

  late DateTime currentDate;

  @override
  void initState() {
    super.initState();
    currentDate = DateTime.parse(widget.initialDate);
    fetchStudentsAndAttendance();
  }

  String get dateString => currentDate.toIso8601String().split('T').first;

  bool get canGoForward {
    final today = DateTime.now();
    final cleanToday = DateTime(today.year, today.month, today.day);
    return currentDate.isBefore(cleanToday);
  }

  int get presentCount => students.where((student) {
    return attendanceData[student['id'].toString()] == 'present';
  }).length;

  int get absentCount => students.where((student) {
    return attendanceData[student['id'].toString()] == 'absent';
  }).length;

  int get unmarkedCount => students.length - presentCount - absentCount;

  String _dateOnly(DateTime date) {
    return DateTime(
      date.year,
      date.month,
      date.day,
    ).toIso8601String().split('T').first;
  }

  int _absenceStreakFor(String studentId) {
    final previous = _priorAbsenceStreak[studentId] ?? 0;
    final status = attendanceData[studentId];

    if (status == 'present') return 0;
    if (status == 'absent') return previous + 1;

    return previous;
  }

  bool _needsParentFollowUp(String studentId) {
    return _absenceStreakFor(studentId) >= 4;
  }

  Future<void> fetchStudentsAndAttendance() async {
    if (!mounted) return;

    setState(() {
      isLoading = true;
      errorMessage = null;
    });

    try {
      final historyStart = _dateOnly(
        currentDate.subtract(const Duration(days: 60)),
      );

      final results = await Future.wait([
        supabase
            .from('students')
            .select('id, name, stream, created_at, contact_number')
            .eq('batch_id', widget.batchId)
            .eq('is_archived', false)
            .order('name', ascending: true),
        supabase
            .from('attendance')
            .select('student_id, status')
            .eq('batch_id', widget.batchId)
            .eq('date', dateString),
        supabase
            .from('attendance')
            .select('student_id, date, status')
            .eq('batch_id', widget.batchId)
            .gte('date', historyStart)
            .lt('date', dateString)
            .order('date', ascending: false),
      ]);

      final studentRows = sortStudents(results[0]);
      final attendanceRows = results[1];
      final historyRows = results[2];

      final activeIds = studentRows
          .map((student) => student['id'].toString())
          .toSet();

      final fetchedAttendance = <String, String>{};
      final fetchedStreaks = <String, int>{};

      for (final student in studentRows) {
        fetchedStreaks[student['id'].toString()] = 0;
      }

      for (final row in attendanceRows) {
        final id = row['student_id'].toString();

        if (!activeIds.contains(id)) continue;

        fetchedAttendance[id] = row['status'].toString();
      }

      final historyByStudent = <String, List<Map<String, dynamic>>>{};

      for (final rawRow in historyRows) {
        final row = Map<String, dynamic>.from(rawRow);
        final id = row['student_id']?.toString();

        if (id == null || !activeIds.contains(id)) {
          continue;
        }

        historyByStudent.putIfAbsent(id, () => []).add(row);
      }

      for (final entry in historyByStudent.entries) {
        entry.value.sort(
          (a, b) => b['date'].toString().compareTo(a['date'].toString()),
        );

        var streak = 0;

        for (final row in entry.value) {
          final status = row['status']?.toString();

          if (status == 'absent') {
            streak++;
            continue;
          }

          if (status == 'present') break;
        }

        fetchedStreaks[entry.key] = streak;
      }

      if (!mounted) return;

      setState(() {
        students = studentRows;

        attendanceData
          ..clear()
          ..addAll(fetchedAttendance);
        _persistedAttendanceIds
          ..clear()
          ..addAll(fetchedAttendance.keys);

        _priorAbsenceStreak
          ..clear()
          ..addAll(fetchedStreaks);

        modifiedStudents.clear();

        isLoading = false;
        errorMessage = null;
      });
    } catch (e) {
      debugPrint('Attendance load error: $e');

      if (!mounted) return;

      setState(() {
        isLoading = false;
        errorMessage =
            'Unable to load attendance. '
            'Check your connection and try again.';
      });
    }
  }

  void _setStatus(String studentId, String status) {
    setState(() {
      attendanceData[studentId] = status;
      modifiedStudents.add(studentId);
    });
  }

  void _markAll(String status) {
    setState(() {
      for (final student in students) {
        final id = student['id'].toString();
        attendanceData[id] = status;
        modifiedStudents.add(id);
      }
    });
  }

  Future<void> _openAddStudentDialog() async {
    if (_isAddingStudent || isSaving) return;

    final batch = FeeBatch(
      id: widget.batchId,
      name: widget.batchName,
      classLevel: widget.classLevel,
    );
    final request = await showAcademyAddStudentDialog(
      context: context,
      batches: [batch],
      initialBatch: batch,
      paymentMonth: '',
      lockBatch: true,
    );
    if (!mounted || request == null) return;

    setState(() => _isAddingStudent = true);
    try {
      await StudentCreationService(supabase).create(
        name: request.name,
        batchId: widget.batchId,
        groupCode: request.groupCode,
        contact: request.contact,
      );
      await fetchStudentsAndAttendance();
      if (mounted) {
        _showMessage('${request.name} added. Today attendance is Present.');
      }
    } catch (error) {
      debugPrint('Admin attendance Add Student error: $error');
      if (mounted) _showMessage('Could not add student.', error: true);
    } finally {
      if (mounted) setState(() => _isAddingStudent = false);
    }
  }

  Future<void> _saveChanges() async {
    if (modifiedStudents.isEmpty || isSaving) {
      if (modifiedStudents.isEmpty) {
        _showMessage('No attendance changes to save.');
      }
      return;
    }

    final shouldOpenReport = unmarkedCount == 0;
    final activeIds = students
        .map((student) => student['id'].toString())
        .toSet();

    final updates = <Map<String, dynamic>>[];

    for (final id in modifiedStudents) {
      if (!activeIds.contains(id)) continue;

      final status = attendanceData[id];
      if (status == null) continue;

      updates.add({
        'student_id': id,
        'batch_id': widget.batchId,
        'date': dateString,
        'status': status,
      });
    }

    if (updates.isEmpty) return;

    setState(() => isSaving = true);

    try {
      final savedRows = <Map<String, dynamic>>[];
      for (final update in updates) {
        final id = update['student_id'] as String;
        final rows = _persistedAttendanceIds.contains(id)
            ? await supabase
                  .from('attendance')
                  .update({'status': update['status']})
                  .eq('student_id', id)
                  .eq('date', dateString)
                  .select('student_id, status')
            : await supabase
                  .from('attendance')
                  .upsert(update, onConflict: 'student_id, date')
                  .select('student_id, status');
        if (rows.length != 1 || rows.first['status'] != update['status']) {
          throw StateError(
            'Attendance correction was not saved for student $id.',
          );
        }
        savedRows.add(Map<String, dynamic>.from(rows.first));
      }

      if (!mounted) return;

      setState(() {
        for (final row in savedRows) {
          final id = row['student_id']?.toString();
          final status = row['status']?.toString();

          if (id != null && status != null) {
            attendanceData[id] = status;
            _persistedAttendanceIds.add(id);
          }
        }

        modifiedStudents.clear();
        isSaving = false;
      });

      if (shouldOpenReport) {
        _showMessage('Attendance saved. Generating monthly report…');
      } else {
        _showMessage(
          'Attendance saved. Updating permanent link; $unmarkedCount student(s) are still unmarked.',
        );
      }
      await _openMonthlyReport(showPreview: shouldOpenReport);
    } catch (e) {
      debugPrint('Attendance save error: $e');

      if (!mounted) return;

      setState(() => isSaving = false);

      _showMessage('Unable to save attendance: $e', error: true);
    }
  }

  Future<void> _openMonthlyReport({bool showPreview = true}) async {
    if (_isGeneratingReport || students.isEmpty) return;
    setState(() => _isGeneratingReport = true);
    try {
      final data = await AttendanceReportService().loadBatchMonth(
        batchId: widget.batchId,
        batchName: widget.batchName,
        month: currentDate,
      );
      final bytes = await AttendanceReportGenerator.generatePng(data);
      if (!mounted) return;
      String? permanentLink;
      try {
        permanentLink = await AttendanceReportPublisher(
          supabase,
        ).publish(batchId: widget.batchId, pngBytes: bytes);
      } catch (error) {
        debugPrint('Admin attendance link publish skipped: $error');
      }
      if (!showPreview) return;
      if (!mounted) return;
      final monthKey = DateFormat('MMM_yyyy').format(currentDate);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AttendanceReportPreviewScreen(
            pngBytes: bytes,
            title: '${widget.batchName} Attendance',
            fileName:
                '${_safeFileName(widget.batchName)}_Attendance_$monthKey.png',
            permanentLink: permanentLink,
          ),
        ),
      );
    } catch (error) {
      debugPrint('Admin attendance report error: $error');
      if (mounted) {
        _showMessage(
          'Attendance was saved, but the monthly report could not be generated.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingReport = false);
    }
  }

  String _safeFileName(String value) => value
      .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');

  Future<bool> _confirmDiscard() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Unsaved Changes'),
          content: Text(
            '${modifiedStudents.length} attendance '
            'change(s) have not been saved. '
            'Discard them?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep Editing'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.danger),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Discard'),
            ),
          ],
        );
      },
    );

    return result ?? false;
  }

  Future<void> _changeToDate(DateTime date) async {
    if (modifiedStudents.isNotEmpty) {
      final discard = await _confirmDiscard();

      if (!discard || !mounted) return;
    }

    setState(() => currentDate = date);
    await fetchStudentsAndAttendance();
  }

  Future<void> _changeDate(int days) async {
    await _changeToDate(currentDate.add(Duration(days: days)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: currentDate,
      firstDate: DateTime(2026, 8, 1),
      lastDate: DateTime.now(),
    );

    if (picked == null || !mounted) return;

    await _changeToDate(picked);
  }

  Future<void> _attemptBack() async {
    if (modifiedStudents.isNotEmpty) {
      final discard = await _confirmDiscard();

      if (!discard || !mounted) return;
    }

    if (widget.onBack != null) {
      widget.onBack!();
      return;
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _archiveStudent(Map<String, dynamic> student) async {
    final name = student['name']?.toString() ?? 'Student';
    String reason = 'Left academy';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Archive Student?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Archive "$name"?\n\n'
                  'Historical attendance and award marks '
                  'will be preserved.',
                ),
                const SizedBox(height: 14),
                TextField(
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Reason (optional)',
                    hintText: 'Left academy',
                  ),
                  onChanged: (value) => reason = value,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Archive'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      await supabase.rpc(
        'archive_student',
        params: {
          'p_student_id': student['id'],
          'p_reason': reason.trim().isEmpty ? 'Left academy' : reason.trim(),
        },
      );

      if (!mounted) return;

      modifiedStudents.remove(student['id'].toString());

      await fetchStudentsAndAttendance();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Student archived. Historical records preserved.'),
          backgroundColor: AppTheme.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Archive failed: $e'),
          backgroundColor: AppTheme.danger,
        ),
      );
    }
  }

  void _showMessage(String message, {bool error = false}) {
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
    return PopScope(
      canPop: modifiedStudents.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _attemptBack();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: _attemptBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            widget.batchName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: 'Add Student',
              onPressed: isLoading || isSaving || _isAddingStudent
                  ? null
                  : _openAddStudentDialog,
              icon: _isAddingStudent
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.person_add_alt_1_rounded),
            ),
            IconButton(
              tooltip: 'Monthly Attendance Report',
              onPressed:
                  isLoading ||
                      isSaving ||
                      _isGeneratingReport ||
                      students.isEmpty
                  ? null
                  : _openMonthlyReport,
              icon: _isGeneratingReport
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.image_outlined),
            ),
            IconButton(
              tooltip: 'Choose Date',
              onPressed: isLoading ? null : _pickDate,
              icon: const Icon(Icons.calendar_month_outlined),
            ),
            const SizedBox(width: 5),
          ],
        ),
        body: AcademyBackground(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Previous Day',
                              onPressed: isLoading
                                  ? null
                                  : () => _changeDate(-1),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: isLoading ? null : _pickDate,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        DateFormat('EEEE').format(currentDate),
                                        style: const TextStyle(
                                          color: AppTheme.textSecondary,
                                          fontSize: 10,
                                        ),
                                      ),
                                      Text(
                                        DateFormat(
                                          'dd MMM yyyy',
                                        ).format(currentDate),
                                        style: const TextStyle(
                                          color: AppTheme.fgNavyBlue,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 17,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Next Day',
                              onPressed: isLoading || !canGoForward
                                  ? null
                                  : () => _changeDate(1),
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                        const Divider(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: _AttendanceBadge(
                                label: 'Total',
                                value: students.length,
                                color: AppTheme.info,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _AttendanceBadge(
                                label: 'Present',
                                value: presentCount,
                                color: AppTheme.success,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _AttendanceBadge(
                                label: 'Absent',
                                value: absentCount,
                                color: AppTheme.danger,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _AttendanceBadge(
                                label: 'Unmarked',
                                value: unmarkedCount < 0 ? 0 : unmarkedCount,
                                color: AppTheme.warning,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _AttendanceBadge(
                                label: 'Changed',
                                value: modifiedStudents.length,
                                color: AppTheme.fgGold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 13),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: isLoading || isSaving
                                    ? null
                                    : () => _markAll('present'),
                                icon: const Icon(Icons.done_all_rounded),
                                label: const Text('Mark All Present'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.success,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: isLoading || isSaving
                                    ? null
                                    : () => _markAll('absent'),
                                icon: const Icon(Icons.close_rounded),
                                label: const Text('Mark All Absent'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: errorMessage != null
                    ? ErrorStateView(
                        message: errorMessage!,
                        onRetry: fetchStudentsAndAttendance,
                      )
                    : isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : students.isEmpty
                    ? const Center(child: Text('No students found.'))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 100),
                        itemCount: students.length,
                        itemBuilder: (context, index) {
                          final student = students[index];

                          final id = student['id'].toString();

                          final status = attendanceData[id];

                          final streak = _absenceStreakFor(id);

                          final followUp = _needsParentFollowUp(id);

                          return Dismissible(
                            key: ValueKey('archive-$id'),
                            background: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: AppTheme.danger,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.centerLeft,
                              padding: const EdgeInsets.only(left: 20),
                              child: const Icon(
                                Icons.archive_outlined,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                            secondaryBackground: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              decoration: BoxDecoration(
                                color: AppTheme.danger,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              child: const Icon(
                                Icons.archive_outlined,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                            confirmDismiss: (direction) async {
                              await _archiveStudent(
                                Map<String, dynamic>.from(student),
                              );
                              return false;
                            },
                            child: Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: followUp
                                      ? AppTheme.danger.withValues(alpha: 0.55)
                                      : AppTheme.border,
                                  width: followUp ? 1.4 : 1,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 18,
                                      backgroundColor: followUp
                                          ? AppTheme.danger.withValues(
                                              alpha: 0.10,
                                            )
                                          : AppTheme.fgNavyBlue.withValues(
                                              alpha: 0.08,
                                            ),
                                      foregroundColor: followUp
                                          ? AppTheme.danger
                                          : AppTheme.fgNavyBlue,
                                      child: Text(
                                        '${index + 1}',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          StudentProfileLink(
                                            studentId: student['id'].toString(),
                                            name:
                                                student['name']?.toString() ??
                                                'Student',
                                            style: TextStyle(
                                              color: followUp
                                                  ? AppTheme.danger
                                                  : AppTheme.textPrimary,
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          StudentTrackingBadges(
                                            student: student,
                                            longAbsent: followUp,
                                            classLevel: widget.classLevel,
                                          ),
                                          if (followUp) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              'Absent $streak '
                                              'consecutive attendance '
                                              'days • Parent follow-up',
                                              style: const TextStyle(
                                                color: AppTheme.danger,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    _StatusButton(
                                      label: 'P',
                                      selected: status == 'present',
                                      selectedColor: AppTheme.success,
                                      onTap: isSaving
                                          ? null
                                          : () => _setStatus(id, 'present'),
                                    ),
                                    const SizedBox(width: 7),
                                    _StatusButton(
                                      label: 'A',
                                      selected: status == 'absent',
                                      selectedColor: AppTheme.danger,
                                      onTap: isSaving
                                          ? null
                                          : () => _setStatus(id, 'absent'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: modifiedStudents.isEmpty
            ? null
            : SafeArea(
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: ElevatedButton.icon(
                    onPressed: isSaving ? null : _saveChanges,
                    icon: isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      isSaving
                          ? 'Saving…'
                          : 'Save ${modifiedStudents.length} Change(s)',
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _StatusButton extends StatelessWidget {
  final String label;
  final bool selected;
  final Color selectedColor;
  final VoidCallback? onTap;

  const _StatusButton({
    required this.label,
    required this.selected,
    required this.selectedColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? selectedColor : AppTheme.surfaceSoft,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 48,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? selectedColor : AppTheme.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : AppTheme.textSecondary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
