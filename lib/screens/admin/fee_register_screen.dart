import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app_theme.dart';
import '../../utils/dashboard_section_header.dart';
import '../../utils/error_state_view.dart';
import '../../utils/fee_register_pdf_generator.dart';

class FeeRegisterScreen extends StatefulWidget {
  const FeeRegisterScreen({super.key});

  @override
  State<FeeRegisterScreen> createState() => _FeeRegisterScreenState();
}

class _FeeRegisterScreenState extends State<FeeRegisterScreen> {
  bool _loading = true;
  bool _generating = false;
  String? _error;
  List<FeeRegisterStudent> _students = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final supabase = Supabase.instance.client;
      final results = await Future.wait([
        supabase
            .from('students')
            .select('name,batch_id,stream,default_fee')
            .eq('is_archived', false),
        supabase.from('batches').select('id,name'),
      ]);
      final batchNames = <String, String>{
        for (final row in results[1])
          row['id'].toString(): row['name'].toString(),
      };
      final students = results[0]
          .map<FeeRegisterStudent>((row) {
            final rawStream = row['stream'];
            return FeeRegisterStudent(
              name: row['name']?.toString() ?? 'Student',
              batchName: batchNames[row['batch_id']?.toString()] ?? '',
              stream: rawStream is List
                  ? rawStream.map((item) => item.toString()).toList()
                  : const [],
              defaultFee: (row['default_fee'] as num?)?.toDouble(),
            );
          })
          .where(
            (student) =>
                FeeRegisterPdfGenerator.classOrder.contains(student.batchName),
          )
          .toList();
      if (!mounted) return;
      setState(() => _students = students);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error =
            'Could not load active students. Check the connection and retry.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _generate({required bool share}) async {
    if (_students.isEmpty) return;
    setState(() => _generating = true);
    try {
      final bytes = await FeeRegisterPdfGenerator.build(students: _students);
      if (share) {
        await Printing.sharePdf(
          bytes: bytes,
          filename: 'Fee_Tracking_Register.pdf',
        );
      } else {
        await Printing.layoutPdf(
          onLayout: (_) async => bytes,
          name: 'Fee_Tracking_Register.pdf',
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('The fee register could not be generated.'),
            backgroundColor: AppTheme.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorStateView(message: _error!, onRetry: _load);
    final months = FeeRegisterPdfGenerator.monthLabels(DateTime.now());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 28),
        children: [
          const DashboardSectionHeader(
            title: 'Fee Tracking Register',
            subtitle: 'Clean class-wise sheet for print and manual tracking',
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.picture_as_pdf_outlined,
                        color: AppTheme.fgNavyBlue,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Ready-to-print register',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${_students.length} active students • one page per class • seven blank rows per page',
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Columns: Stream, Test Session, ${months.join(', ')}',
                    style: const TextStyle(color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _generating
                            ? null
                            : () => _generate(share: false),
                        icon: _generating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.print_outlined),
                        label: Text(
                          _generating ? 'Generating...' : 'Print / Save PDF',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _generating
                            ? null
                            : () => _generate(share: true),
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('Share PDF'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
