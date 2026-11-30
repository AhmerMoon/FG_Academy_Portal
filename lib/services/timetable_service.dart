import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/timetable_image.dart';

class TimetableSnapshot {
  final String filePath;
  final int version;
  final String fileName;
  final DateTime? updatedAt;

  const TimetableSnapshot({
    required this.filePath,
    required this.version,
    required this.fileName,
    this.updatedAt,
  });

  factory TimetableSnapshot.fromJson(Map<String, dynamic> json) =>
      TimetableSnapshot(
        filePath: json['file_path']?.toString() ?? TimetableService.filePath,
        version: (json['version'] as num?)?.toInt() ?? 0,
        fileName: json['file_name']?.toString() ?? 'timetable.jpeg',
        updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
      );
}

class TimetableService {
  static const bucket = 'academy-timetable';
  static const filePath = 'current/timetable-image';

  final SupabaseClient _client;
  TimetableService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  Future<TimetableSnapshot?> fetchSnapshot() async {
    final row = await _client
        .from('timetable_settings')
        .select('file_path,version,file_name,updated_at')
        .eq('id', true)
        .maybeSingle();
    return row == null
        ? null
        : TimetableSnapshot.fromJson(Map<String, dynamic>.from(row));
  }

  Future<Uint8List> download(String path) =>
      _client.storage.from(bucket).download(path);

  Future<void> publish(TimetableImage image) async {
    final error = TimetableImage.validate(image);
    if (error != null) throw ArgumentError(error);
    await _client.storage
        .from(bucket)
        .uploadBinary(
          filePath,
          image.bytes,
          fileOptions: FileOptions(contentType: image.mimeType, upsert: true),
        );
    await _client.rpc(
      'publish_timetable',
      params: {
        'p_file_name': image.fileName,
        'p_mime_type': image.mimeType,
        'p_file_size': image.bytes.length,
      },
    );
  }
}
