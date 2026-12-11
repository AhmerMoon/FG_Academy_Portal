import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/student_name_format.dart';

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
    final formattedName = formatStudentName(name);
    final phone = contact?.trim();

    try {
      final restoredId = await _client.rpc(
        'portal_restore_matching_archived_student',
        params: {
          'p_name': formattedName,
          'p_batch_id': batchId,
          'p_group_code': groupCode,
          'p_contact': phone == null || phone.isEmpty ? null : phone,
        },
      );
      if (restoredId != null) return;
    } on PostgrestException catch (error) {
      // Ordinary new admissions can still work before the new RPC is installed.
      if (!_missingFunction(
        error,
        'portal_restore_matching_archived_student',
      )) {
        rethrow;
      }
    }

    try {
      await _client.rpc(
        'portal_add_student_with_contact',
        params: {
          'p_name': formattedName,
          'p_batch_id': batchId,
          'p_group_code': groupCode,
          'p_contact': phone,
        },
      );
    } on PostgrestException catch (error) {
      if (!_missingFunction(error, 'portal_add_student_with_contact')) rethrow;

      await _client.rpc(
        'portal_add_student_simple',
        params: {
          'p_name': formattedName,
          'p_batch_id': batchId,
          'p_group_code': groupCode,
        },
      );
    }
  }

  bool _missingFunction(PostgrestException error, String function) =>
      error.code == 'PGRST202' ||
      error.code == '42883' ||
      error.message.contains(function);
}
