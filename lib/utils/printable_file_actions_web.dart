import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_picker_web/file_picker_web.dart';
import 'package:web/web.dart' as web;

Future<({String name, Uint8List bytes})?> pickSavedPrintable(
  String name, {
  List<String> folders = const [],
}) async {
  final file = await FilePicker.pickFile(type: FileType.any);
  return file == null
      ? null
      : (name: file.name, bytes: await file.readAsBytes());
}

Future<PlatformFile> readPrintableWebFile(web.File file) {
  if (file.size > 20 * 1024 * 1024) {
    return Future.error(ArgumentError('File must be 20 MB or smaller.'));
  }
  final result = Completer<PlatformFile>();
  final reader = web.FileReader();
  reader.addEventListener(
    'load',
    ((web.Event _) {
      final buffer = (reader.result as JSArrayBuffer?)?.toDart;
      if (buffer == null) {
        if (!result.isCompleted) {
          result.completeError(
            StateError(
              'Could not read the selected file. Choose a local copy.',
            ),
          );
        }
        return;
      }
      final bytes = buffer.asUint8List();
      if (!result.isCompleted) {
        result.complete(
          WebPlatformFile(
            name: file.name,
            uri: Uri.parse('about:blank'),
            bytesLength: bytes.length,
            bytes: bytes,
          ),
        );
      }
    }).toJS,
  );
  reader.addEventListener(
    'error',
    ((web.Event _) {
      if (!result.isCompleted) {
        result.completeError(
          StateError('Could not read the selected file. Choose a local copy.'),
        );
      }
    }).toJS,
  );
  reader.addEventListener(
    'abort',
    ((web.Event _) {
      if (!result.isCompleted) {
        result.completeError(
          StateError('File reading stopped. Please choose the file again.'),
        );
      }
    }).toJS,
  );
  try {
    reader.readAsArrayBuffer(file);
  } catch (error) {
    result.completeError(error);
  }
  return result.future;
}

Future<bool> savePrintable(
  Uint8List bytes,
  String name,
  String mimeType, {
  List<String> folders = const [],
}) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mimeType));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
  // Give the browser time to consume the object URL before releasing it.
  Future<void>.delayed(
    const Duration(minutes: 1),
    () => web.URL.revokeObjectURL(url),
  );
  return true;
}

Future<void> ensureTestSessionDirectories() async {}

Future<bool> savePrintableIfMissing(
  Uint8List bytes,
  String name,
  String mimeType, {
  List<String> folders = const [],
  bool replaceIfDifferent = false,
}) => savePrintable(bytes, name, mimeType, folders: folders);

Future<String?> openPrintableWord(
  Uint8List bytes,
  String name,
  String mimeType, {
  List<String> folders = const [],
}) async {
  await savePrintable(bytes, name, mimeType);
  return null;
}

Future<void> openPrintablePdfInWord(
  Uint8List bytes,
  String name, {
  List<String> folders = const [],
}) => throw StateError('Direct opening in Word requires the Windows app.');
