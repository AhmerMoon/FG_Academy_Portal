import 'package:supabase_flutter/supabase_flutter.dart';

class StudentCreationService {
  StudentCreationService([SupabaseClient? client])
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<void> create({
    required String name,
    required String batchId,
    required String groupCode,
    String? contact,
  }) async {
    final restored = await _restoreMatchingArchivedStudent(
      name: name,
      batchId: batchId,
      contact: contact,
    );
    if (restored) return;

    try {
      await _client.rpc(
        'portal_add_student_with_contact',
        params: {
          'p_name': name,
          'p_batch_id': batchId,
          'p_group_code': groupCode,
          'p_contact': contact,
        },
      );
    } on PostgrestException catch (error) {
      final missingFunction =
          error.code == 'PGRST202' ||
          error.code == '42883' ||
          error.message.contains('portal_add_student_with_contact');
      if (!missingFunction) rethrow;

      await _client.rpc(
        'portal_add_student_simple',
        params: {
          'p_name': name,
          'p_batch_id': batchId,
          'p_group_code': groupCode,
        },
      );
    }
  }

  Future<bool> _restoreMatchingArchivedStudent({
    required String name,
    required String batchId,
    String? contact,
  }) async {
    List<dynamic> archived;
    try {
      archived = await _client
          .from('students')
          .select('id,name')
          .eq('batch_id', batchId)
          .eq('is_archived', true);
    } on PostgrestException {
      // Teachers cannot read the archive. Their normal add rules remain in
      // force; administrators get the automatic restore path below.
      return false;
    }

    final target = _studentNameKey(name);
    if (target.isEmpty) return false;
    final match = archived
        .map((row) => Map<String, dynamic>.from(row as Map))
        .where(
          (row) => _studentNameKey(row['name']?.toString() ?? '') == target,
        )
        .firstOrNull;
    if (match == null) return false;

    final studentId = match['id']?.toString();
    if (studentId == null || studentId.isEmpty) return false;

    await _client.rpc('restore_student', params: {'p_student_id': studentId});

    final trimmedContact = contact?.trim();
    if (trimmedContact != null && trimmedContact.isNotEmpty) {
      try {
        await _client
            .from('students')
            .update({'contact_number': trimmedContact})
            .eq('id', studentId);
      } catch (_) {
        // A restore must never fail merely because an optional contact update
        // was blocked by an older database setup.
      }
    }

    try {
      final today = DateTime.now().toIso8601String().split('T').first;
      await _client.from('attendance').upsert({
        'student_id': studentId,
        'batch_id': batchId,
        'date': today,
        'status': 'present',
      }, onConflict: 'student_id,date');
    } catch (_) {
      // The student is already restored even if an older attendance policy
      // does not allow the optional first-day Present mark.
    }
    return true;
  }

  String _studentNameKey(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'\bmuhammad\b'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), '');
}
