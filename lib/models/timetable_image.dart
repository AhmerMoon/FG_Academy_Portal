import 'dart:typed_data';

class TimetableImage {
  final Uint8List bytes;
  final String fileName;
  final String mimeType;

  const TimetableImage({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  static const maxBytes = 8 * 1024 * 1024;

  static String? validate(TimetableImage image) {
    if (image.bytes.isEmpty) return 'Choose a timetable image first.';
    if (image.bytes.length > maxBytes) {
      return 'Timetable image must be 8 MB or smaller.';
    }
    if (image.mimeType != 'image/jpeg' && image.mimeType != 'image/png') {
      return 'Only PNG, JPG and JPEG timetable images are supported.';
    }
    return null;
  }
}
