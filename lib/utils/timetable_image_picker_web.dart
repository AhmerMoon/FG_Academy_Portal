import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../models/timetable_image.dart';

const bool timetableClipboardAvailable = true;

Future<TimetableImage?> pickTimetableImage() {
  final result = Completer<TimetableImage?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.png,.jpg,.jpeg,image/png,image/jpeg';
  // iOS Safari can reject a click on a display:none input.
  input.style
    ..position = 'fixed'
    ..left = '-1000px'
    ..top = '0'
    ..width = '1px'
    ..height = '1px'
    ..opacity = '0';

  void finish(TimetableImage? image, [Object? error]) {
    input.remove();
    if (result.isCompleted) return;
    if (error == null) {
      result.complete(image);
    } else {
      result.completeError(error);
    }
  }

  input.addEventListener(
    'change',
    ((web.Event _) {
      final file = input.files?.item(0);
      if (file == null) {
        finish(null);
        return;
      }
      _readFile(file).then(
        finish,
        onError: (Object error, StackTrace _) => finish(null, error),
      );
    }).toJS,
  );
  input.addEventListener('cancel', ((web.Event _) => finish(null)).toJS);
  web.document.body!.append(input);
  try {
    input.click();
  } catch (error) {
    finish(null, error);
  }
  return result.future;
}

Future<TimetableImage> _readFile(web.File file) async {
  final bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
  final image = TimetableImage(
    bytes: bytes,
    fileName: file.name,
    mimeType: _mimeType(file.name, file.type),
  );
  final error = TimetableImage.validate(image);
  if (error != null) throw ArgumentError(error);
  return image;
}

Future<TimetableImage?> pasteTimetableImage() async {
  final items = (await web.window.navigator.clipboard.read().toDart).toDart;
  for (final item in items) {
    final types = item.types.toDart.map((type) => type.toDart).toList();
    final type =
        types.where((value) => value == 'image/png').firstOrNull ??
        types.where((value) => value == 'image/jpeg').firstOrNull;
    if (type == null) continue;
    final blob = await item.getType(type).toDart;
    final bytes = (await blob.arrayBuffer().toDart).toDart.asUint8List();
    final image = TimetableImage(
      bytes: bytes,
      fileName:
          'timetable_${DateTime.now().millisecondsSinceEpoch}.${type == 'image/png' ? 'png' : 'jpeg'}',
      mimeType: type,
    );
    final error = TimetableImage.validate(image);
    if (error != null) throw ArgumentError(error);
    return image;
  }
  throw StateError('No PNG or JPEG image was found in the clipboard.');
}

String _mimeType(String name, String browserType) {
  if (browserType == 'image/png' || browserType == 'image/jpeg') {
    return browserType;
  }
  return name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
}
