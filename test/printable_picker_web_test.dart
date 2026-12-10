@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:academy_portal/widgets/printable_file_picker_button_web.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  testWidgets('web button exposes a direct file input and reads selection', (
    tester,
  ) async {
    final picked = Completer<PlatformFile?>();
    final errors = <Object>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrintableFilePickerButton(
            enabled: true,
            label: 'Attach PDF / Word',
            onPicked: (file) async => picked.complete(file),
            onError: errors.add,
            onBusyChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final input =
        web.document.querySelector('input[data-printable-picker]')!
            as web.HTMLInputElement;
    expect(input.style.width, '100%');
    expect(input.style.height, '100%');
    expect(input.disabled, isFalse);
    expect(input.accept, isEmpty);

    final bytes = Uint8List.fromList([37, 80, 68, 70, 45]);
    final transfer = web.DataTransfer();
    transfer.items.add(
      web.File(
        [bytes.toJS].toJS,
        'mobile-paper.pdf',
        web.FilePropertyBag(type: 'application/pdf'),
      ),
    );
    input.files = transfer.files;
    input.dispatchEvent(web.Event('change'));
    final file = await tester.runAsync(
      () => picked.future.timeout(const Duration(seconds: 3)),
    );
    expect(file?.name, 'mobile-paper.pdf');
    expect(await file!.readAsBytes(), bytes);
    expect(errors, isEmpty);
    expect(input.value, isEmpty);
  });
}
