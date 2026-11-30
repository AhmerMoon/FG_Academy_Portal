import 'package:file_picker/file_picker.dart';

import '../models/timetable_image.dart';

const bool timetableClipboardAvailable = false;

Future<TimetableImage?> pickTimetableImage() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: const ['png', 'jpg', 'jpeg'],
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return TimetableImage(
    bytes: bytes,
    fileName: file.name,
    mimeType: _mimeType(file.name),
  );
}

Future<TimetableImage?> pasteTimetableImage() async => null;

String _mimeType(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
}
