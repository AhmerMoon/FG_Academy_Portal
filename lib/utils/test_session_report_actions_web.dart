import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

Future<void> saveOrShareTestSessionReport(
  Uint8List bytes,
  String fileName,
  String title,
) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'image/png', name: fileName)],
      text: title,
      subject: title,
      downloadFallbackEnabled: true,
    ),
  );
}
