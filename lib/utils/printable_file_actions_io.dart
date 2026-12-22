import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

Future<PlatformFile?> pickPrintableFile() => FilePicker.pickFile(
  type: FileType.custom,
  allowedExtensions: const ['pdf', 'doc', 'docx'],
);

Future<({String name, Uint8List bytes})?> pickSavedPrintable(
  String name, {
  List<String> folders = const [],
}) async {
  if (Platform.isWindows) {
    final file = await _windowsPrintableFile(name, folders);
    if (await file.exists()) {
      final bytes = await file.readAsBytes();
      return (name: name, bytes: bytes);
    }
  }
  final file = await FilePicker.pickFile(type: FileType.any);
  return file == null
      ? null
      : (name: file.name, bytes: await file.readAsBytes());
}

Future<bool> savePrintable(
  Uint8List bytes,
  String name,
  String mimeType, {
  List<String> folders = const [],
}) async {
  if (Platform.isWindows) {
    await _saveWindowsPrintable(bytes, name, folders);
    return true;
  }
  final path = await FilePicker.saveFile(
    dialogTitle: 'Save printable',
    fileName: name,
    bytes: bytes,
    mimeType: mimeType,
  );
  return path != null;
}

/// Creates the complete on-PC question bank structure before any paper is
/// saved. This makes the folders predictable for every administrator.
Future<void> ensureTestSessionDirectories() async {
  if (!Platform.isWindows) return;
  final root = File(Platform.resolvedExecutable).parent;
  const levels = ['9', '10', '11', '12'];
  const subjects = [
    'Physics',
    'Chemistry',
    'Mathematics',
    'English',
    'Computer',
    'Biology',
  ];
  for (final level in levels) {
    for (final subject in subjects) {
      await Directory(
        [
          root.path,
          'Test Session',
          level,
          subject,
        ].join(Platform.pathSeparator),
      ).create(recursive: true);
    }
  }
}

/// Saves only when this exact local paper does not already exist. It is used
/// by Save All so repeat clicks download just newly submitted requests.
Future<bool> savePrintableIfMissing(
  Uint8List bytes,
  String name,
  String mimeType, {
  List<String> folders = const [],
  bool replaceIfDifferent = false,
}) async {
  if (!Platform.isWindows) {
    return savePrintable(bytes, name, mimeType, folders: folders);
  }
  final file = await _windowsPrintableFile(name, folders);
  if (await file.exists()) {
    if (!replaceIfDifferent) return false;
    final current = await file.readAsBytes();
    if (current.length == bytes.length) {
      var same = true;
      for (var index = 0; index < bytes.length; index++) {
        if (current[index] != bytes[index]) {
          same = false;
          break;
        }
      }
      if (same) return false;
    }
  }
  await file.writeAsBytes(bytes, flush: true);
  return true;
}

Future<File> _saveWindowsPrintable(
  Uint8List bytes,
  String name,
  List<String> folders,
) async {
  final file = await _windowsPrintableFile(name, folders);
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<File> _windowsPrintableFile(String name, List<String> folders) async {
  if (folders.isNotEmpty && folders.first == 'Test Session') {
    await ensureTestSessionDirectories();
  }
  final appDirectory = File(Platform.resolvedExecutable).parent;
  final safeFolders = folders
      .map(_safePathPart)
      .where((part) => part.isNotEmpty)
      .toList();
  final directory = Directory(
    [appDirectory.path, ...safeFolders].join(Platform.pathSeparator),
  );
  await directory.create(recursive: true);
  return File(
    '${directory.path}${Platform.pathSeparator}${_safeFileName(name)}',
  );
}

String _safePathPart(String value) => value
    .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
    .replaceAll(RegExp(r'[. ]+$'), '')
    .trim();

String _safeFileName(String value) {
  final safe = _safePathPart(value);
  return safe.isEmpty ? 'printable' : safe;
}

Future<String?> openPrintableWord(
  Uint8List bytes,
  String name,
  String mimeType, {
  List<String> folders = const [],
}) async {
  if (Platform.isWindows) {
    final file = await _saveWindowsPrintable(bytes, name, folders);
    final result = await OpenFilex.open(file.path, type: mimeType);
    if (result.type != ResultType.done) {
      throw StateError(
        'The file was saved, but Word or a compatible document viewer could not open it.',
      );
    }
    return file.path;
  }
  final root = await getTemporaryDirectory();
  final directory = Directory(
    '${root.path}${Platform.pathSeparator}academy_printables',
  );
  await directory.create(recursive: true);
  // Reap only this feature's previous temporary files, never user downloads.
  await for (final entry in directory.list()) {
    if (entry is File &&
        (await entry.lastModified()).isBefore(
          DateTime.now().subtract(const Duration(days: 1)),
        )) {
      try {
        await entry.delete();
      } catch (_) {
        /* A viewer may still hold it. */
      }
    }
  }
  final safeName = name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final file = File(
    '${directory.path}${Platform.pathSeparator}${DateTime.now().microsecondsSinceEpoch}_$safeName',
  );
  await file.writeAsBytes(bytes, flush: true);
  final result = await OpenFilex.open(file.path, type: mimeType);
  if (result.type != ResultType.done) {
    throw StateError(
      'Install Word or a compatible document viewer, or download the file.',
    );
  }
  return null;
}

Future<void> openPrintablePdfInWord(
  Uint8List bytes,
  String name, {
  List<String> folders = const [],
}) async {
  if (!Platform.isWindows) {
    throw StateError('Opening a PDF in Word requires the Windows app.');
  }
  final file = await _saveWindowsPrintable(bytes, name, folders);
  final word = await _findWordExecutable();
  if (word == null) {
    throw StateError(
      'PDF saved in Test Session, but Microsoft Word was not found on this PC.',
    );
  }
  await Process.start(word, [file.path], mode: ProcessStartMode.detached);
}

Future<String?> _findWordExecutable() async {
  const keys = [
    r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\WINWORD.EXE',
    r'HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\WINWORD.EXE',
    r'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\WINWORD.EXE',
  ];
  for (final key in keys) {
    final result = await Process.run('reg.exe', ['query', key, '/ve']);
    if (result.exitCode != 0) continue;
    final match = RegExp(
      r'REG_SZ\s+([^\r\n]+)',
    ).firstMatch(result.stdout.toString());
    final path = match?.group(1)?.trim();
    if (path != null && await File(path).exists()) return path;
  }
  final onPath = await Process.run('where.exe', ['WINWORD.EXE']);
  if (onPath.exitCode == 0) {
    for (final line in onPath.stdout.toString().split(RegExp(r'[\r\n]+'))) {
      final path = line.trim();
      if (path.isNotEmpty && await File(path).exists()) return path;
    }
  }
  return null;
}
