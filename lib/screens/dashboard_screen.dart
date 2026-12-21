import 'dart:async';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'award_lists_screen.dart';
import 'feedback_screen.dart';
import 'printables_screen.dart';
import '../app_theme.dart';
import '../services/auth_service.dart';
import '../utils/automation_launcher.dart';
import '../utils/dashboard_section_header.dart';
import '../utils/error_state_view.dart';
import '../utils/list_sorting.dart';
import '../utils/windows_update_prompt.dart';
import '../widgets/academy_background.dart';
import '../widgets/admin_insights_panel.dart';
import '../widgets/student_profile_link.dart';
import 'admin/admin_attendance_tab.dart';
import 'admin/students_tab.dart';
import 'login_screen.dart';
import 'profile_screen.dart';
import 'teacher_batches_screen.dart';
import 'test_session_screen.dart';
import 'timetable_screen.dart';
import 'admin/teachers_tab.dart';
import '../services/award_draft_store.dart';

class DashboardScreen extends StatefulWidget {
  final String userRole;

  const DashboardScreen({super.key, required this.userRole});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  int _selectedIndex = 0;
  Widget? _activeSubScreen;

  int _totalStudents = 0;
  int _totalBatches = 0;

  List<Map<String, dynamic>> _batchStrengths = [];
  List<_DashboardStudent> _weakStudents = const [];
  List<_DashboardStudent> _newStudents = const [];

  bool _isLoadingStats = true;
  String? _statsError;
  int _pendingPrintables = 0;
  int _pendingTeacherRequests = 0;
  int _unmarkedAttendanceBatches = 0;
  Timer? _printablesTimer;
  bool _countLoading = false;
  int _insightsRevision = 0;

  bool get _isAdmin => widget.userRole == 'admin';

  List<_NavigationItem> get _items {
    if (_isAdmin) {
      return const [
        _NavigationItem(
          index: 0,
          label: 'Dashboard',
          icon: Icons.dashboard_outlined,
          selectedIcon: Icons.dashboard_rounded,
        ),
        _NavigationItem(
          index: 1,
          label: 'Students',
          icon: Icons.people_outline_rounded,
          selectedIcon: Icons.people_rounded,
        ),
        _NavigationItem(
          index: 3,
          label: 'Attendance',
          icon: Icons.fact_check_outlined,
          selectedIcon: Icons.fact_check_rounded,
        ),
        _NavigationItem(
          index: 5,
          label: 'Award Lists',
          icon: Icons.emoji_events_outlined,
          selectedIcon: Icons.emoji_events_rounded,
        ),
        _NavigationItem(
          index: 6,
          label: 'Teachers',
          icon: Icons.co_present_outlined,
          selectedIcon: Icons.co_present_rounded,
        ),
        _NavigationItem(
          index: 8,
          label: 'Printables',
          icon: Icons.print_outlined,
          selectedIcon: Icons.print_rounded,
        ),
        _NavigationItem(
          index: 9,
          label: 'Test Session',
          icon: Icons.assignment_outlined,
          selectedIcon: Icons.assignment_rounded,
        ),
        _NavigationItem(
          index: 11,
          label: 'Timetable',
          icon: Icons.calendar_view_week_outlined,
          selectedIcon: Icons.calendar_view_week_rounded,
        ),
        _NavigationItem(
          index: 12,
          label: 'Feedback',
          icon: Icons.feedback_outlined,
          selectedIcon: Icons.feedback_rounded,
        ),
      ];
    }

    return const [
      _NavigationItem(
        index: 0,
        label: 'My Batches',
        icon: Icons.folder_open_outlined,
        selectedIcon: Icons.folder_rounded,
      ),
      _NavigationItem(
        index: 1,
        label: 'Award Lists',
        icon: Icons.emoji_events_outlined,
        selectedIcon: Icons.emoji_events_rounded,
      ),
      _NavigationItem(
        index: 3,
        label: 'Printables',
        icon: Icons.print_outlined,
        selectedIcon: Icons.print_rounded,
      ),
      _NavigationItem(
        index: 4,
        label: 'Test Session',
        icon: Icons.assignment_outlined,
        selectedIcon: Icons.assignment_rounded,
      ),
      _NavigationItem(
        index: 6,
        label: 'Timetable',
        icon: Icons.calendar_view_week_outlined,
        selectedIcon: Icons.calendar_view_week_rounded,
      ),
      _NavigationItem(
        index: 12,
        label: 'Feedback',
        icon: Icons.feedback_outlined,
        selectedIcon: Icons.feedback_rounded,
      ),
    ];
  }

  @override
  void initState() {
    super.initState();

    if (WindowsUpdatePrompt.supported) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.delayed(const Duration(seconds: 2));
        if (mounted) await WindowsUpdatePrompt.check(context);
      });
    }

    if (_isAdmin) {
      _fetchDashboardStats();
      WidgetsBinding.instance.addObserver(this);
      _refreshPrintableCount();
      _printablesTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _refreshPrintableCount(),
      );
    }
  }

  @override
  void dispose() {
    _printablesTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isAdmin && state == AppLifecycleState.resumed) {
      _refreshPrintableCount();
      _fetchDashboardStats();
    }
  }

  Future<void> _refreshPrintableCount() async {
    if (!_isAdmin || _countLoading) return;
    _countLoading = true;
    try {
      final counts = await Future.wait<int>([
        Supabase.instance.client
            .from('printable_requests')
            .count(CountOption.exact)
            .eq('status', 'pending')
            .gt('expires_at', DateTime.now().toUtc().toIso8601String()),
        Supabase.instance.client
            .from('teacher_registration_requests')
            .count(CountOption.exact)
            .eq('status', 'pending'),
      ]);
      if (mounted &&
          (counts[0] != _pendingPrintables ||
              counts[1] != _pendingTeacherRequests)) {
        setState(() {
          _pendingPrintables = counts[0];
          _pendingTeacherRequests = counts[1];
        });
      }
    } catch (error) {
      debugPrint('Admin badge refresh failed: $error');
    } finally {
      _countLoading = false;
    }
  }

  Widget _printableBadge({Widget? child}) => Tooltip(
    message: '$_pendingPrintables pending printables',
    child: Badge.count(
      count: _pendingPrintables,
      isLabelVisible: _pendingPrintables > 0,
      backgroundColor: AppTheme.danger,
      textColor: Colors.white,
      child: child,
    ),
  );

  Widget _attendanceBadge({Widget? child}) => Tooltip(
    message:
        '$_unmarkedAttendanceBatches classes have unmarked attendance today',
    child: Badge.count(
      count: _unmarkedAttendanceBatches,
      isLabelVisible: _unmarkedAttendanceBatches > 0,
      backgroundColor: AppTheme.danger,
      textColor: Colors.white,
      child: child,
    ),
  );

  Widget _teacherRequestBadge({Widget? child}) => Tooltip(
    message: '$_pendingTeacherRequests pending teacher access requests',
    child: Badge.count(
      count: _pendingTeacherRequests,
      isLabelVisible: _pendingTeacherRequests > 0,
      backgroundColor: AppTheme.danger,
      textColor: Colors.white,
      child: child,
    ),
  );

  Widget _navigationIcon(_NavigationItem item, {bool selected = false}) {
    final icon = Icon(selected ? item.selectedIcon : item.icon);
    if (_isAdmin && item.index == 8) return _printableBadge(child: icon);
    if (_isAdmin && item.index == 3) return _attendanceBadge(child: icon);
    if (_isAdmin && item.index == 6) {
      return _teacherRequestBadge(child: icon);
    }
    return icon;
  }

  Future<bool> _confirmLeavingAwardDraft() async {
    final onAwards = _isAdmin ? _selectedIndex == 5 : _selectedIndex == 1;

    if (!onAwards) return true;

    final userId = Supabase.instance.client.auth.currentUser?.id;

    if (userId == null || !AwardDraftStore.hasPendingDrafts(userId)) {
      return true;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Award List not submitted'),
          content: const Text(
            'Aapke kuch marks abhi Supabase par save '
            'nahi hue.\n\n'
            'Draft is phone par saved hai. '
            'Wapas aakar Submit Results dabana zaroori hai.\n\n'
            'Kya aap phir bhi tab change karna chahte hain?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep Editing'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Leave'),
            ),
          ],
        );
      },
    );

    return confirmed == true;
  }

  void _selectSection(int index) async {
    if (index == _selectedIndex && _activeSubScreen == null) {
      return;
    }

    if (!await _confirmLeavingAwardDraft()) {
      return;
    }

    if (!mounted) return;

    setState(() {
      _selectedIndex = index;
      _activeSubScreen = null;
    });

    if (_isAdmin) {
      if (index == 0) {
        _refreshStats();
      } else {
        _fetchDashboardStats();
      }
    }
    if (_isAdmin) _refreshPrintableCount();
  }

  void _navigateToSubScreen(Widget screen) {
    setState(() {
      _activeSubScreen = screen;
    });
  }

  void _closeSubScreen() {
    setState(() {
      _activeSubScreen = null;
    });
    if (_isAdmin) {
      _refreshStats();
    }
  }

  void _openProfile() {
    _selectSection(_isAdmin ? 7 : 2);
  }

  Future<void> _refreshStats() async {
    if (mounted) {
      setState(() {
        _isLoadingStats = true;
        _statsError = null;
        _insightsRevision++;
      });
    }

    await _fetchDashboardStats();
  }

  Future<void> _fetchDashboardStats() async {
    final supabase = Supabase.instance.client;
    final now = DateTime.now();
    final today = DateFormat('yyyy-MM-dd').format(now);
    final monthStart = DateFormat(
      'yyyy-MM-dd',
    ).format(DateTime(now.year, now.month));

    try {
      final results = await Future.wait([
        supabase
            .from('students')
            .select('id, batch_id, name, contact_number, created_at')
            .eq('is_archived', false),
        supabase.from('batches').select('id, name, class_level'),
        supabase
            .from('attendance')
            .select('student_id,batch_id')
            .eq('date', today),
        supabase
            .from('attendance')
            .select('student_id,status')
            .gte('date', monthStart)
            .lte('date', today),
      ]);

      final students = results[0];
      final batches = results[1];
      final attendance = results[2];
      final monthAttendance = results[3];

      final strengths = <String, int>{};

      for (final student in students) {
        final id = student['batch_id']?.toString();

        if (id != null) {
          strengths[id] = (strengths[id] ?? 0) + 1;
        }
      }

      final activeIds = students
          .map((student) => student['id']?.toString())
          .whereType<String>()
          .toSet();
      final markedByBatch = <String, Set<String>>{};
      for (final row in attendance) {
        final studentId = row['student_id']?.toString();
        final batchId = row['batch_id']?.toString();
        if (studentId == null ||
            batchId == null ||
            !activeIds.contains(studentId)) {
          continue;
        }
        markedByBatch.putIfAbsent(batchId, () => {}).add(studentId);
      }
      final unmarkedBatchCount = strengths.entries
          .where(
            (entry) =>
                entry.value > 0 &&
                (markedByBatch[entry.key]?.length ?? 0) < entry.value,
          )
          .length;

      final mapped = batches.map<Map<String, dynamic>>((batch) {
        final id = batch['id'].toString();

        return {
          'id': id,
          'name': batch['name']?.toString() ?? 'Batch',
          'class_level': (batch['class_level'] as num?)?.toInt() ?? 0,
          'strength': strengths[id] ?? 0,
        };
      }).toList();

      final sorted = sortBatches(mapped);
      final batchNames = <String, String>{
        for (final batch in batches)
          batch['id'].toString(): batch['name']?.toString() ?? 'Batch',
      };
      final monthlyStats = <String, _AttendanceSummary>{};
      for (final row in monthAttendance) {
        final studentId = row['student_id']?.toString();
        if (studentId == null || !activeIds.contains(studentId)) continue;
        final status = row['status']?.toString();
        if (status != 'present' && status != 'absent') continue;
        final current = monthlyStats[studentId] ?? const _AttendanceSummary();
        monthlyStats[studentId] = current.copyWith(
          marked: current.marked + 1,
          absences: current.absences + (status == 'absent' ? 1 : 0),
        );
      }

      final weekStart = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: now.weekday - 1));
      final dashboardStudents = students.map((student) {
        final id = student['id'].toString();
        final contact = student['contact_number']?.toString().trim();
        return _DashboardStudent(
          id: id,
          name: student['name']?.toString() ?? 'Student',
          batchName: batchNames[student['batch_id']?.toString()] ?? 'Batch',
          joinedAt: DateTime.tryParse(
            student['created_at']?.toString() ?? '',
          )?.toLocal(),
          contactMissing: contact == null || contact.isEmpty,
          attendance: monthlyStats[id] ?? const _AttendanceSummary(),
        );
      }).toList();
      final weakStudents =
          dashboardStudents
              .where(
                (student) =>
                    student.attendance.marked >= 3 &&
                    student.attendance.absences >= 2,
              )
              .toList()
            ..sort((a, b) {
              final absent = b.attendance.absences.compareTo(
                a.attendance.absences,
              );
              return absent != 0 ? absent : a.name.compareTo(b.name);
            });
      final newStudents =
          dashboardStudents
              .where(
                (student) =>
                    student.joinedAt != null &&
                    !student.joinedAt!.isBefore(weekStart),
              )
              .toList()
            ..sort((a, b) => b.joinedAt!.compareTo(a.joinedAt!));

      if (!mounted) return;

      setState(() {
        _totalStudents = students.length;
        _totalBatches = batches.length;
        _unmarkedAttendanceBatches = unmarkedBatchCount;

        _batchStrengths = sorted
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _weakStudents = weakStudents;
        _newStudents = newStudents;

        _isLoadingStats = false;
        _statsError = null;
      });
    } catch (e) {
      debugPrint('Dashboard stats error: $e');

      if (!mounted) return;

      setState(() {
        _isLoadingStats = false;
        _statsError = 'Unable to load academy statistics.';
      });
    }
  }

  Future<void> _logout() async {
    if (!await _confirmLeavingAwardDraft()) {
      return;
    }

    if (!mounted) return;

    try {
      await AuthService().signOut();

      final box = Hive.box('settings');

      await box.put('isLoggedIn', false);
      await box.put('role', '');
      await box.put('username', '');
    } catch (e) {
      debugPrint('Logout error: $e');

      if (!mounted) return;

      _showMessage('Could not log out.', error: true);
      return;
    }

    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Future<void> _startAutomation() async {
    final started = await launchAutomation();

    if (!mounted) return;

    _showMessage(
      started
          ? 'WhatsApp report automation started.'
          : 'Automation could not start.',
      error: !started,
    );
  }

  void _showMessage(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppTheme.danger : AppTheme.success,
      ),
    );
  }

  Widget _profile() {
    return ProfileScreen(
      userRole: widget.userRole,
      onChangePassword: () {
        _showMessage('Change Password will be connected later.');
      },
      onLogout: _logout,
    );
  }

  Widget _screen({required bool desktopMode}) {
    if (_isAdmin) {
      if (_activeSubScreen != null) {
        return _activeSubScreen!;
      }

      switch (_selectedIndex) {
        case 0:
          return _adminDashboard();

        case 1:
          return StudentsTab(
            onNavigate: desktopMode ? _navigateToSubScreen : null,
            onBack: desktopMode ? _closeSubScreen : null,
          );

        case 3:
          return AdminAttendanceTab(
            onNavigate: desktopMode ? _navigateToSubScreen : null,
            onBack: desktopMode ? _closeSubScreen : null,
          );

        case 5:
          return AwardListsScreen(userRole: widget.userRole);

        case 6:
          return TeachersTab(onChanged: _refreshPrintableCount);

        case 7:
          return _profile();

        case 8:
          return PrintablesScreen(
            isAdmin: true,
            onChanged: _refreshPrintableCount,
          );

        case 9:
          return TestSessionScreen(userRole: widget.userRole);

        case 11:
          return const TimetableScreen(isAdmin: true);

        case 12:
          return const FeedbackScreen(isAdmin: true);

        default:
          return _adminDashboard();
      }
    }

    switch (_selectedIndex) {
      case 0:
        return const TeacherBatchesScreen();

      case 1:
        return AwardListsScreen(userRole: widget.userRole);

      case 2:
        return _profile();

      case 3:
        return const PrintablesScreen(isAdmin: false);

      case 4:
        return TestSessionScreen(userRole: widget.userRole);

      case 6:
        return const TimetableScreen(isAdmin: false);

      case 12:
        return const FeedbackScreen(isAdmin: false);

      default:
        return const TeacherBatchesScreen();
    }
  }

  String get _currentTitle {
    if (_isAdmin && _selectedIndex == 7) {
      return 'Profile';
    }

    if (!_isAdmin && _selectedIndex == 2) {
      return 'Profile';
    }

    for (final item in _items) {
      if (item.index == _selectedIndex) {
        return item.label;
      }
    }

    return 'Academy Portal';
  }

  int get _mobileAdminIndex {
    switch (_selectedIndex) {
      case 0:
        return 0;

      case 1:
        return 1;

      case 3:
        return 2;

      case 7:
        return 0;

      case 8:
        return 3;

      case 9:
        return 4;

      default:
        return 0;
    }
  }

  void _selectMobileAdmin(int index) {
    switch (index) {
      case 0:
        _selectSection(0);
        break;

      case 1:
        _selectSection(1);
        break;

      case 2:
        _selectSection(3);
        break;

      case 3:
        _selectSection(8);
        break;

      case 4:
        _selectSection(9);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        final desktop = width >= 1180;
        final tablet = width >= 720 && width < 1180;
        final mobile = width < 720;

        final content = AcademyBackground(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              mobile ? 3 : 10,
              mobile ? 3 : 7,
              mobile ? 3 : 10,
              mobile ? 3 : 8,
            ),
            child: _screen(desktopMode: !mobile),
          ),
        );

        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: AppTheme.backgroundLight,
          appBar: mobile
              ? AppBar(
                  toolbarHeight: 50,
                  title: Text(_currentTitle),
                  leading: IconButton(
                    tooltip: 'Menu',
                    onPressed: () {
                      _scaffoldKey.currentState?.openDrawer();
                    },
                    icon: const Icon(Icons.menu_rounded),
                  ),
                  actions: [
                    if (_isAdmin && _selectedIndex == 0)
                      IconButton(
                        tooltip: 'Refresh',
                        onPressed: _isLoadingStats ? null : _refreshStats,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                  ],
                )
              : null,
          drawer: mobile ? _mobileDrawer() : null,
          bottomNavigationBar: mobile ? _mobileNavigation() : null,
          body: desktop
              ? Row(
                  children: [
                    _desktopSidebar(),
                    Expanded(child: content),
                  ],
                )
              : tablet
              ? Row(
                  children: [
                    _tabletRail(),
                    Expanded(child: content),
                  ],
                )
              : content,
        );
      },
    );
  }

  Widget _desktopSidebar() {
    final username = Hive.box(
      'settings',
    ).get('username', defaultValue: _isAdmin ? 'admin' : 'teacher').toString();

    return Container(
      width: 278,
      decoration: const BoxDecoration(gradient: AppTheme.brandGradient),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              child: Column(
                children: [
                  Container(
                    width: 82,
                    height: 82,
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.fgGold, width: 2),
                    ),
                    child: Image.asset('assets/images/app_logo_bg.png'),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Academy Portal',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Text(
                    'Evening Coaching Classes',
                    style: TextStyle(
                      color: AppTheme.fgGold,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 2,
                    width: 120,
                    decoration: const BoxDecoration(
                      gradient: AppTheme.goldGradient,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 11),
                children: _items.map((item) {
                  final selected = _selectedIndex == item.index;

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Material(
                      color: selected
                          ? Colors.white.withValues(alpha: 0.13)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _selectSection(item.index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                selected ? item.selectedIcon : item.icon,
                                color: selected
                                    ? AppTheme.fgGold
                                    : Colors.white70,
                                size: 24,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  item.label,
                                  style: TextStyle(
                                    color: selected
                                        ? Colors.white
                                        : Colors.white70,
                                    fontSize: 14,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (_isAdmin &&
                                  item.index == 8 &&
                                  _pendingPrintables > 0)
                                _printableBadge(),
                              if (_isAdmin &&
                                  item.index == 3 &&
                                  _unmarkedAttendanceBatches > 0)
                                _attendanceBadge(),
                              if (_isAdmin &&
                                  item.index == 6 &&
                                  _pendingTeacherRequests > 0)
                                _teacherRequestBadge(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            if (WindowsUpdatePrompt.supported)
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 4, 13, 0),
                child: OutlinedButton.icon(
                  onPressed: () =>
                      WindowsUpdatePrompt.check(context, manual: true),
                  icon: const Icon(Icons.system_update_alt_rounded, size: 18),
                  label: const Text('Check Updates'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                ),
              ),
            Container(
              margin: const EdgeInsets.all(13),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: _openProfile,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: AppTheme.fgGold,
                                foregroundColor: AppTheme.fgNavyBlue,
                                child: Text(
                                  username.isEmpty
                                      ? '?'
                                      : username[0].toUpperCase(),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      username,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      _isAdmin ? 'Administrator' : 'Teacher',
                                      style: const TextStyle(
                                        color: Colors.white60,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Colors.white60,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Logout',
                    onPressed: _logout,
                    icon: const Icon(
                      Icons.logout_rounded,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabletRail() {
    final selectedPosition = _items.indexWhere(
      (item) => item.index == _selectedIndex,
    );

    return NavigationRail(
      scrollable: true,
      selectedIndex: selectedPosition >= 0 ? selectedPosition : null,
      labelType: NavigationRailLabelType.all,
      minWidth: 82,
      groupAlignment: -0.75,
      leading: Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 18),
        child: Container(
          width: 52,
          height: 52,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.fgGold),
          ),
          child: Image.asset('assets/images/app_logo_bg.png'),
        ),
      ),
      trailing: Expanded(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 15),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (WindowsUpdatePrompt.supported)
                  IconButton(
                    tooltip: 'Check for Updates',
                    onPressed: () =>
                        WindowsUpdatePrompt.check(context, manual: true),
                    icon: const Icon(
                      Icons.system_update_alt_rounded,
                      color: Colors.white70,
                    ),
                  ),
                IconButton(
                  tooltip: 'Profile',
                  onPressed: _openProfile,
                  icon: const Icon(
                    Icons.person_outline_rounded,
                    color: Colors.white70,
                  ),
                ),
                IconButton(
                  tooltip: 'Logout',
                  onPressed: _logout,
                  icon: const Icon(Icons.logout_rounded, color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
      ),
      onDestinationSelected: (position) {
        _selectSection(_items[position].index);
      },
      destinations: _items.map((item) {
        return NavigationRailDestination(
          icon: _navigationIcon(item),
          selectedIcon: _navigationIcon(item, selected: true),
          label: Text(
            item.label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _mobileDrawer() {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(gradient: AppTheme.brandGradient),
              child: Row(
                children: [
                  Container(
                    width: 62,
                    height: 62,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: AppTheme.fgGold),
                    ),
                    child: Image.asset('assets/images/app_logo_bg.png'),
                  ),
                  const SizedBox(width: 13),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Academy Portal',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Evening Coaching Classes',
                          style: TextStyle(
                            color: AppTheme.fgGold,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(10),
                children: _items.map((item) {
                  final selected = item.index == _selectedIndex;

                  return ListTile(
                    selected: selected,
                    selectedTileColor: AppTheme.fgNavyBlue.withValues(
                      alpha: 0.07,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                    leading: Icon(
                      selected ? item.selectedIcon : item.icon,
                      color: selected
                          ? AppTheme.fgNavyBlue
                          : AppTheme.textSecondary,
                    ),
                    title: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                    trailing:
                        _isAdmin && item.index == 8 && _pendingPrintables > 0
                        ? _printableBadge()
                        : _isAdmin &&
                              item.index == 3 &&
                              _unmarkedAttendanceBatches > 0
                        ? _attendanceBadge()
                        : _isAdmin &&
                              item.index == 6 &&
                              _pendingTeacherRequests > 0
                        ? _teacherRequestBadge()
                        : null,
                    onTap: () {
                      Navigator.of(context).pop();
                      _selectSection(item.index);
                    },
                  );
                }).toList(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: _mobileAccountCard(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: OutlinedButton.icon(
                onPressed: _logout,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Logout'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.danger,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileNavigation() {
    if (!_isAdmin) {
      const order = [0, 1, 3, 4, 5];
      return NavigationBar(
        selectedIndex: order.indexOf(_selectedIndex),
        onDestinationSelected: (index) => _selectSection(order[index]),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.folder_open_outlined),
            selectedIcon: Icon(Icons.folder_rounded),
            label: 'Batches',
          ),
          NavigationDestination(
            icon: Icon(Icons.emoji_events_outlined),
            selectedIcon: Icon(Icons.emoji_events_rounded),
            label: 'Awards',
          ),
          NavigationDestination(
            icon: Icon(Icons.print_outlined),
            selectedIcon: Icon(Icons.print_rounded),
            label: 'Printables',
          ),
          NavigationDestination(
            icon: Icon(Icons.assignment_outlined),
            selectedIcon: Icon(Icons.assignment_rounded),
            label: 'Tests',
          ),
          NavigationDestination(
            icon: Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note_rounded),
            label: 'Schedule',
          ),
        ],
      );
    }

    return NavigationBar(
      selectedIndex: _mobileAdminIndex,
      onDestinationSelected: _selectMobileAdmin,
      destinations: [
        const NavigationDestination(
          icon: Icon(Icons.dashboard_outlined),
          selectedIcon: Icon(Icons.dashboard_rounded),
          label: 'Home',
        ),
        const NavigationDestination(
          icon: Icon(Icons.people_outline_rounded),
          selectedIcon: Icon(Icons.people_rounded),
          label: 'Students',
        ),
        NavigationDestination(
          icon: _attendanceBadge(child: const Icon(Icons.fact_check_outlined)),
          selectedIcon: _attendanceBadge(
            child: const Icon(Icons.fact_check_rounded),
          ),
          label: 'Attendance',
        ),
        NavigationDestination(
          icon: _printableBadge(child: const Icon(Icons.print_outlined)),
          selectedIcon: _printableBadge(child: const Icon(Icons.print_rounded)),
          label: 'Printables',
        ),
        const NavigationDestination(
          icon: Icon(Icons.assignment_outlined),
          selectedIcon: Icon(Icons.assignment_rounded),
          label: 'Tests',
        ),
      ],
    );
  }

  Widget _mobileAccountCard() {
    final username = Hive.box(
      'settings',
    ).get('username', defaultValue: _isAdmin ? 'admin' : 'teacher').toString();

    return Material(
      color: AppTheme.fgNavyBlue.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () {
          Navigator.of(context).pop();
          _openProfile();
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AppTheme.fgGold,
                foregroundColor: AppTheme.fgNavyBlue,
                child: Text(
                  username.isEmpty ? '?' : username[0].toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      _isAdmin ? 'Administrator' : 'Teacher',
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }

  Widget _adminDashboard() {
    if (_statsError != null && !_isLoadingStats) {
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: DashboardSectionHeader(
              title: 'Administration Dashboard',
              subtitle: 'Academy operations overview',
              trailing: IconButton(
                color: Colors.white,
                onPressed: _refreshStats,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
          ),
          SliverFillRemaining(
            child: ErrorStateView(
              message: _statsError!,
              onRetry: _refreshStats,
            ),
          ),
        ],
      );
    }

    final average = _totalBatches == 0 ? 0.0 : _totalStudents / _totalBatches;

    return RefreshIndicator(
      onRefresh: _refreshStats,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: DashboardSectionHeader(
              title: 'Administration Dashboard',
              subtitle: DateFormat('EEEE, dd MMMM yyyy').format(DateTime.now()),
              trailing: IconButton(
                color: Colors.white,
                onPressed: _isLoadingStats ? null : _refreshStats,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
          ),
          if (_isLoadingStats)
            const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator()),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 26),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _AcademyOverviewCard(
                    totalStudents: _totalStudents,
                    averageStrength: average,
                  ),

                  const SizedBox(height: 14),
                  AdminInsightsPanel(key: ValueKey(_insightsRevision)),

                  const SizedBox(height: 14),
                  _studentWatchCards(),

                  const SizedBox(height: 14),
                  _strengthCard(),

                  if (isWindowsPlatform) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 17,
                          vertical: 8,
                        ),
                        leading: Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF25D366,
                            ).withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const FaIcon(
                            FontAwesomeIcons.whatsapp,
                            color: Color(0xFF19984B),
                            size: 25,
                          ),
                        ),
                        title: const Text(
                          'WhatsApp Attendance Reports',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        subtitle: const Text(
                          'Launch the Windows reporting automation.',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _startAutomation,
                      ),
                    ),
                  ],
                ]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _studentWatchCards() => LayoutBuilder(
    builder: (context, constraints) {
      final weak = _studentWatchCard(
        title: 'Needs Follow-up',
        icon: Icons.warning_amber_rounded,
        color: AppTheme.danger,
        students: _weakStudents,
        emptyText:
            'No students have 2+ absences from 3 or more marked days this month.',
        kind: _StudentWatchKind.followUp,
      );
      final newStudents = _studentWatchCard(
        title: 'New This Week',
        icon: Icons.person_add_alt_1_rounded,
        color: AppTheme.success,
        students: _newStudents,
        emptyText: 'No students were added since Monday.',
        kind: _StudentWatchKind.newStudents,
      );
      return constraints.maxWidth >= 780
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: weak),
                const SizedBox(width: 14),
                Expanded(child: newStudents),
              ],
            )
          : Column(children: [weak, const SizedBox(height: 14), newStudents]);
    },
  );

  Widget _studentWatchCard({
    required String title,
    required IconData icon,
    required Color color,
    required List<_DashboardStudent> students,
    required String emptyText,
    required _StudentWatchKind kind,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (students.isNotEmpty)
                TextButton(
                  onPressed: () => _showStudentWatchList(title, students, kind),
                  child: Text('View all (${students.length})'),
                ),
            ],
          ),
          if (students.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 7, 0, 5),
              child: Text(
                emptyText,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            )
          else
            ...students
                .take(4)
                .map((student) => _studentWatchTile(student, kind)),
        ],
      ),
    ),
  );

  Widget _studentWatchTile(_DashboardStudent student, _StudentWatchKind kind) {
    final detail = kind == _StudentWatchKind.followUp
        ? '${student.batchName} · ${student.attendance.absences} absent / ${student.attendance.marked} marked (${student.attendance.percent}% attendance)'
        : '${student.batchName} · Joined ${DateFormat('EEE, dd MMM').format(student.joinedAt!)}';
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 17,
        backgroundColor:
            (kind == _StudentWatchKind.followUp
                    ? AppTheme.danger
                    : AppTheme.success)
                .withValues(alpha: 0.11),
        foregroundColor: kind == _StudentWatchKind.followUp
            ? AppTheme.danger
            : AppTheme.success,
        child: Icon(
          kind == _StudentWatchKind.followUp
              ? Icons.person_search_outlined
              : Icons.person_add_alt_1_rounded,
          size: 19,
        ),
      ),
      title: StudentProfileLink(
        studentId: student.id,
        name: student.name,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '$detail${student.contactMissing ? ' · Contact missing' : ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Future<void> _showStudentWatchList(
    String title,
    List<_DashboardStudent> students,
    _StudentWatchKind kind,
  ) => showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                itemCount: students.length,
                itemBuilder: (_, index) =>
                    _studentWatchTile(students[index], kind),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _strengthCard() {
    final maximum = _batchStrengths.isEmpty
        ? 1
        : _batchStrengths
              .map((item) => (item['strength'] as num?)?.toInt() ?? 0)
              .fold<int>(
                1,
                (previous, current) => current > previous ? current : previous,
              );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.bar_chart_rounded,
                  color: AppTheme.fgNavyBlue,
                  size: 27,
                ),
                SizedBox(width: 9),
                Text(
                  'Batch Strength',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ..._batchStrengths.map((batch) {
              final strength = (batch['strength'] as num?)?.toInt() ?? 0;

              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            batch['name']?.toString() ?? 'Batch',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Container(
                          constraints: const BoxConstraints(minWidth: 52),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            gradient: AppTheme.goldGradient,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '$strength',
                            style: const TextStyle(
                              color: AppTheme.fgNavyBlue,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: LinearProgressIndicator(
                        value: strength / maximum,
                        minHeight: 9,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _NavigationItem {
  final int index;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const _NavigationItem({
    required this.index,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });
}

enum _StudentWatchKind { followUp, newStudents }

class _AttendanceSummary {
  final int marked;
  final int absences;

  const _AttendanceSummary({this.marked = 0, this.absences = 0});

  _AttendanceSummary copyWith({int? marked, int? absences}) =>
      _AttendanceSummary(
        marked: marked ?? this.marked,
        absences: absences ?? this.absences,
      );

  int get percent => marked == 0
      ? 100
      : (((marked - absences) / marked) * 100).round().clamp(0, 100);
}

class _DashboardStudent {
  final String id;
  final String name;
  final String batchName;
  final DateTime? joinedAt;
  final bool contactMissing;
  final _AttendanceSummary attendance;

  const _DashboardStudent({
    required this.id,
    required this.name,
    required this.batchName,
    required this.joinedAt,
    required this.contactMissing,
    required this.attendance,
  });
}

class _AcademyOverviewCard extends StatelessWidget {
  final int totalStudents;
  final double averageStrength;

  const _AcademyOverviewCard({
    required this.totalStudents,
    required this.averageStrength,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        decoration: const BoxDecoration(gradient: AppTheme.brandGradient),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.groups_2_rounded,
                color: AppTheme.fgGold,
                size: 29,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ACTIVE STUDENTS',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  Text(
                    '$totalStudents',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      height: 1.05,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            Container(width: 1, height: 45, color: Colors.white24),
            const SizedBox(width: 16),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'AVERAGE / CLASS',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  averageStrength.toStringAsFixed(1),
                  style: const TextStyle(
                    color: AppTheme.fgGold,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
