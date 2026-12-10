import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:academy_portal/models/test_session_models.dart';
import 'package:academy_portal/utils/test_session_report_generator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<int>> pixel(Uint8List png, int x, int y) async {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final offset = (y * image.width + x) * 4;
    final color = List<int>.generate(
      4,
      (index) => rgba!.getUint8(offset + index),
    );
    image.dispose();
    codec.dispose();
    return color;
  }

  test('combined Test Session report generates a valid PNG', () async {
    const data = TestSessionReportData(
      batchName: '11th Boys',
      classLevel: 11,
      testNo: 1,
      title: 'Combined Class Report',
      incomplete: true,
      completedSubjects: 4,
      requiredSubjects: 6,
      columns: [
        TestSessionReportColumn(
          key: 'Phy',
          label: 'Physics',
          subjectCodes: ['Phy'],
          maxMarks: 40,
        ),
        TestSessionReportColumn(
          key: 'elective',
          label: 'Computer / Biology',
          subjectCodes: ['Comp', 'Bio'],
        ),
      ],
      rows: [
        TestSessionReportRow(
          name: 'Ali Ahmed',
          cells: {'Phy': '32/40', 'elective': 'C: 30/40'},
        ),
        TestSessionReportRow(
          name: 'Hamza Khan',
          cells: {'Phy': 'A', 'elective': 'B: 35/40'},
        ),
      ],
    );

    final bytes = await TestSessionReportGenerator.generate(data);
    expect(bytes.length, greaterThan(1000));
    expect(bytes.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);
  });

  test('sorts names A to Z and uses Award List result colors', () async {
    const data = TestSessionReportData(
      batchName: '9th Boys',
      classLevel: 9,
      testNo: 1,
      title: 'Combined Class Report',
      incomplete: false,
      completedSubjects: 2,
      requiredSubjects: 2,
      columns: [
        TestSessionReportColumn(
          key: 'Phy',
          label: 'Physics',
          subjectCodes: ['Phy'],
        ),
        TestSessionReportColumn(
          key: 'elective',
          label: 'Computer / Biology',
          subjectCodes: ['Comp', 'Bio'],
        ),
      ],
      rows: [
        TestSessionReportRow(
          name: 'Zara',
          cells: {'Phy': '32/40', 'elective': 'B: —'},
        ),
        TestSessionReportRow(
          name: 'Ali',
          cells: {'Phy': '10/40', 'elective': 'B: A'},
        ),
        TestSessionReportRow(
          name: 'Hamza',
          cells: {'Phy': '20/40', 'elective': 'C: 20/40'},
        ),
      ],
    );

    final png = await TestSessionReportGenerator.generate(data);
    // Sample the top-left interior of each result cell, away from its text.
    expect(await pixel(png, 446, 244), [244, 204, 204, 255]);
    expect(await pixel(png, 446, 292), [255, 242, 204, 255]);
    expect(await pixel(png, 446, 340), [217, 234, 211, 255]);
    expect(await pixel(png, 1052, 244), [231, 230, 230, 255]);
  });
}
