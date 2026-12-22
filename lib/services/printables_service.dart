import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/printable_request.dart';

class PrintablesService {
  final SupabaseClient _client;
  static const bucket = 'test-printables';
  PrintablesService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  Future<List<PrintableRequest>> fetchRequests() async {
    final rows = await _client
        .from('printable_requests')
        .select()
        .neq('status', 'uploading')
        .gt('expires_at', DateTime.now().toUtc().toIso8601String())
        .order('test_date')
        .order('created_at');
    return rows.map(PrintableRequest.fromJson).toList();
  }

  Future<List<Map<String, dynamic>>> fetchChoices() async {
    final results = await Future.wait<dynamic>([
      _client.rpc('printable_submission_choices'),
      _client.from('batches').select('id,class_level'),
      _client
          .from('students')
          .select('id,batch_id,stream')
          .eq('is_archived', false),
      _client
          .from('attendance')
          .select('student_id,batch_id,status')
          .eq(
            'date',
            pakistanToday()
                .subtract(const Duration(days: 1))
                .toIso8601String()
                .split('T')
                .first,
          ),
    ]);
    return applyPrintableSubjectCopyCounts(
      choices: results[0] as List,
      batches: results[1] as List,
      students: results[2] as List,
      attendance: results[3] as List,
    );
  }

  Future<Map<String, int>> recommendedPrints(
    List<PrintableRequest> requests,
  ) async {
    if (requests.isEmpty) return {};
    final yesterday = pakistanToday().subtract(const Duration(days: 1));
    final results = await Future.wait<dynamic>([
      _client.from('batches').select('id,name,class_level'),
      _client
          .from('students')
          .select('id,batch_id,stream')
          .eq('is_archived', false),
      _client
          .from('attendance')
          .select('student_id,status')
          .eq('date', yesterday.toIso8601String().split('T').first),
    ]);
    final batches = List<Map<String, dynamic>>.from(results[0] as List);
    final students = List<Map<String, dynamic>>.from(results[1] as List);
    final attendance = List<Map<String, dynamic>>.from(results[2] as List);
    final levelByBatch = {
      for (final batch in batches)
        batch['id'].toString(): (batch['class_level'] as num).toInt(),
    };
    final present = {
      for (final row in attendance)
        if (row['status'] == 'present') row['student_id'].toString(),
    };
    final marked = {
      for (final row in attendance)
        if (row['status'] == 'present' || row['status'] == 'absent')
          row['student_id'].toString(),
    };
    final result = <String, int>{};
    for (final request in requests) {
      final level = int.tryParse(
        RegExp(r'\d+').firstMatch(request.batchName)?.group(0) ?? '',
      );
      if (level == null) continue;
      final eligible = students
          .where(
            (student) =>
                levelByBatch[student['batch_id']?.toString()] == level &&
                ((student['stream'] as List?) ?? const [])
                    .map((s) => s.toString())
                    .contains(request.subjectCode),
          )
          .toList();
      if (eligible.isEmpty) continue;
      final count = eligible
          .where((student) => present.contains(student['id'].toString()))
          .length;
      if (eligible.every(
        (student) => marked.contains(student['id'].toString()),
      )) {
        result[request.id] = count;
      }
    }
    return result;
  }

  Future<void> submit({
    required String batchId,
    required String subjectCode,
    required String title,
    required DateTime testDate,
    required int copies,
    required String notes,
    required String fileName,
    required String paperType,
    required Uint8List bytes,
  }) async {
    final reservation = await _upload(
      batchId: batchId,
      subjectCode: subjectCode,
      title: title,
      testDate: testDate,
      copies: copies,
      notes: notes,
      fileName: fileName,
      bytes: bytes,
    );
    await _client.rpc(
      'finalize_printable_request',
      params: {'p_request_id': reservation['id']},
    );
    await _setPaperType(reservation['id'] as String, paperType);
  }

  Future<Map<String, dynamic>> _upload({
    required String batchId,
    required String subjectCode,
    required String title,
    required DateTime testDate,
    required int copies,
    required String notes,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final error = validatePrintableFile(fileName, bytes.length);
    if (error != null) throw ArgumentError(error);
    final params = <String, dynamic>{
      'p_batch_id': batchId,
      'p_subject_code': subjectCode,
      'p_title': title.trim(),
      'p_test_date': testDate.toIso8601String().split('T').first,
      'p_copies': copies,
      'p_notes': notes.trim(),
      'p_file_name': fileName,
      'p_file_size': bytes.length,
    };
    final reservation = Map<String, dynamic>.from(
      await _client.rpc('reserve_printable_request', params: params) as Map,
    );
    await _client.storage
        .from(bucket)
        .uploadBinary(
          reservation['file_path'] as String,
          bytes,
          fileOptions: FileOptions(
            contentType: printableMimeType(fileName),
            upsert: false,
          ),
        );
    return reservation;
  }

  /// A replacement uploads separately. The server switches files only after
  /// upload succeeds, so a failed upload leaves the original request intact.
  Future<bool> updateRequest(
    PrintableRequest request, {
    required String batchId,
    required String subjectCode,
    required DateTime testDate,
    required int copies,
    required String fileName,
    Uint8List? bytes,
    required String paperType,
  }) async {
    Map<String, dynamic>? replacement;
    if (bytes != null) {
      replacement = await _upload(
        batchId: batchId,
        subjectCode: subjectCode,
        title: fileName.length > 120 ? fileName.substring(0, 120) : fileName,
        testDate: testDate,
        copies: copies,
        notes: request.notes,
        fileName: fileName,
        bytes: bytes,
      );
    }
    await _client.rpc(
      'edit_printable_request',
      params: {
        'p_request_id': request.id,
        'p_batch_id': batchId,
        'p_subject_code': subjectCode,
        'p_test_date': testDate.toIso8601String().split('T').first,
        'p_copies': copies,
        'p_upload_id': replacement?['id'],
      },
    );
    await _setPaperType(request.id, paperType);
    if (replacement != null) {
      try {
        await deleteRequests(requestId: replacement['id'] as String);
      } catch (_) {
        // The edit already committed. Report cleanup separately, never claim
        // that the edit failed or delete the newly selected attachment.
        return false;
      }
    }
    return true;
  }

  Future<void> _setPaperType(String requestId, String paperType) async {
    if (paperType != printablePaperNormal &&
        paperType != printablePaperTestSession) {
      throw ArgumentError('Choose Normal Test or Test Session.');
    }
    await _client.rpc(
      'set_printable_paper_type',
      params: {'p_request_id': requestId, 'p_paper_type': paperType},
    );
  }

  Future<int> deleteRequests({String? requestId, bool all = false}) async {
    final result = await _client.rpc(
      'prepare_printable_delete',
      params: {'p_request_id': requestId, 'p_all': all},
    );
    final rows = (result as List)
        .map((r) => Map<String, dynamic>.from(r as Map))
        .toList();
    for (var offset = 0; offset < rows.length; offset += 100) {
      final end = offset + 100 < rows.length ? offset + 100 : rows.length;
      final batch = rows.sublist(offset, end);
      await _client.storage
          .from(bucket)
          .remove(batch.map((row) => row['file_path'] as String).toList());
      await _client.rpc(
        'finish_printable_delete',
        params: {'p_ids': batch.map((row) => row['id'] as String).toList()},
      );
    }
    return rows.length;
  }

  Future<Uint8List> download(PrintableRequest request) async {
    if (request.isExpired) {
      throw StateError('This printable has expired. Refresh the list.');
    }
    return _client.storage.from(bucket).download(request.filePath);
  }

  Future<String> signedPrintUrl(PrintableRequest request) =>
      _client.storage.from(bucket).createSignedUrl(request.filePath, 600);

  Future<Uint8List> downloadOriginal(PrintableRequest request) async {
    return _client.storage.from(bucket).download(request.originalFilePath);
  }

  Future<void> uploadFinalPaper(
    PrintableRequest request, {
    required String fileName,
    required Uint8List bytes,
  }) async {
    final error = validatePrintableFile(fileName, bytes.length);
    if (error != null) throw ArgumentError(error);
    final path =
        await _client.rpc(
              'admin_reserve_final_printable',
              params: {
                'p_request_id': request.id,
                'p_file_name': fileName,
                'p_file_size': bytes.length,
              },
            )
            as String;
    await _client.storage
        .from(bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: printableMimeType(fileName)),
        );
    await _client.rpc(
      'admin_finalize_final_printable',
      params: {'p_request_id': request.id, 'p_file_path': path},
    );
  }

  Future<void> setPrinted(PrintableRequest request, bool printed) async {
    await _client.rpc(
      'admin_set_printable_printed',
      params: {'p_request_id': request.id, 'p_printed': printed},
    );
  }
}

List<Map<String, dynamic>> applyPrintableSubjectCopyCounts({
  required List choices,
  required List batches,
  required List students,
  List attendance = const [],
}) {
  final classByBatch = <String, int>{
    for (final batch in batches)
      if (batch['class_level'] is num)
        batch['id'].toString(): (batch['class_level'] as num).toInt(),
  };
  final counts = <int, Map<String, int>>{};
  final presentIds = <String>{
    for (final row in attendance)
      if (row['status'] == 'present') row['student_id'].toString(),
  };
  final markedStudentIds = <String>{
    for (final row in attendance)
      if (row['status'] == 'present' || row['status'] == 'absent')
        row['student_id'].toString(),
  };
  final presentCounts = <int, Map<String, int>>{};
  for (final student in students) {
    final classLevel = classByBatch[student['batch_id']?.toString()];
    if (classLevel == null) continue;
    final subjects = ((student['stream'] as List?) ?? const [])
        .map((code) => code.toString())
        .toSet();
    final classCounts = counts.putIfAbsent(classLevel, () => <String, int>{});
    for (final subject in subjects) {
      classCounts[subject] = (classCounts[subject] ?? 0) + 1;
      if (presentIds.contains(student['id']?.toString())) {
        final classPresent = presentCounts.putIfAbsent(
          classLevel,
          () => <String, int>{},
        );
        classPresent[subject] = (classPresent[subject] ?? 0) + 1;
      }
    }
  }
  return choices.map<Map<String, dynamic>>((row) {
    final choice = Map<String, dynamic>.from(row as Map);
    final classLevel = classByBatch[choice['batch_id']?.toString()];
    final subject = choice['subject_code']?.toString();
    final classStudents = students.where(
      (student) =>
          classByBatch[student['batch_id']?.toString()] == classLevel &&
          ((student['stream'] as List?) ?? const [])
              .map((code) => code.toString())
              .contains(subject),
    );
    final hasYesterdayAttendance =
        classStudents.isNotEmpty &&
        classStudents.every(
          (student) => markedStudentIds.contains(student['id']?.toString()),
        );
    final total = counts[classLevel]?[subject];
    final copies = total == null
        ? null
        : hasYesterdayAttendance
        ? (presentCounts[classLevel]?[subject] ?? 0) + 2
        : total;
    choice['suggested_copies'] = copies != null && copies > 0 ? copies : null;
    choice['copies_from_attendance'] = hasYesterdayAttendance;
    return choice;
  }).toList();
}
