import 'dart:convert';

import 'package:academy_portal/models/test_session_models.dart';
import 'package:academy_portal/utils/test_session_print_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('A4 print PDF can fit a class on one page or use readable pages', () async {
    final data = TestSessionReportData(
      batchName: '9th Boys',
      classLevel: 9,
      testNo: 1,
      title: 'Combined Class Report',
      incomplete: false,
      completedSubjects: 1,
      requiredSubjects: 1,
      columns: const [
        TestSessionReportColumn(
          key: 'Phy', label: 'Physics', subjectCodes: ['Phy'], maxMarks: 40,
        ),
      ],
      rows: List.generate(40, (i) => TestSessionReportRow(
        name: 'Student $i', cells: const {'Phy': '25/40'},
      )),
    );

    final one = await TestSessionPrintPdf.build(
      data, mode: TestSessionPdfMode.fitOnePage,
    );
    final readable = await TestSessionPrintPdf.build(
      data, mode: TestSessionPdfMode.readablePages,
    );
    expect(ascii.decode(one.take(4).toList()), '%PDF');
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(one)).length, 1);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(readable)).length, 2);
  });
}
