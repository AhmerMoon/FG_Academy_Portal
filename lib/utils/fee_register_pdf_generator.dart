import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class FeeRegisterStudent {
  final String name;
  final String batchName;
  final List<String> stream;
  final double? defaultFee;

  const FeeRegisterStudent({
    required this.name,
    required this.batchName,
    required this.stream,
    required this.defaultFee,
  });
}

class FeeRegisterPdfGenerator {
  FeeRegisterPdfGenerator._();

  static const classOrder = [
    '9th Boys',
    '9th Girls',
    '10th Boys',
    '10th Girls',
    '11th Boys',
    '11th Girls',
    '12th Boys',
    '12th Girls',
  ];

  static List<String> monthLabels(DateTime date) {
    return List.generate(4, (index) {
      final value = DateTime(date.year, date.month + index - 1);
      return DateFormat('MMM').format(value);
    });
  }

  static String streamLabel(List<String> stream, {required String batchName}) {
    final values = stream.map((item) => item.trim().toLowerCase()).toSet();
    if (values.contains('comp')) {
      return batchName.startsWith('11th') || batchName.startsWith('12th')
          ? 'FCS'
          : 'Computer';
    }
    if (values.contains('bio')) {
      return values.contains('math') ? 'Biology' : 'Pre-Med';
    }
    if (values.contains('chem') && values.contains('math')) {
      return 'Pre-Eng';
    }
    return '-';
  }

  static Future<Uint8List> build({
    required List<FeeRegisterStudent> students,
    DateTime? referenceDate,
  }) async {
    final date = referenceDate ?? DateTime.now();
    final months = monthLabels(date);
    final previousMonth = DateTime(date.year, date.month - 1);
    final document = pw.Document(
      title: 'Fee & Test Session Tracking Register',
      author: 'Academy Portal',
    );

    for (final className in classOrder) {
      final rows =
          students.where((student) => student.batchName == className).toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );

      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(14.4),
          build: (context) => pw.Column(
            children: [
              pw.Text(
                'FGEIs Evening Coaching Classes Wah Cantt.',
                style: pw.TextStyle(
                  fontSize: 14.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                '$className - Fee & Test Session Tracking Register',
                style: pw.TextStyle(
                  fontSize: 10.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Expanded(
                child: pw.LayoutBuilder(
                  builder: (context, constraints) => _table(
                    rows,
                    months,
                    previousMonth,
                    tableHeight: constraints!.maxHeight,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return document.save();
  }

  static pw.Widget _table(
    List<FeeRegisterStudent> students,
    List<String> months,
    DateTime previousMonth, {
    required double tableHeight,
  }) {
    final headerStyle = pw.TextStyle(
      fontSize: 8.2,
      fontWeight: pw.FontWeight.bold,
    );
    final bodyStyle = const pw.TextStyle(fontSize: 8.7);
    final cells = <List<String>>[
      ['Sr.', 'Student Name', 'Stream', 'Test Session', ...months],
      ...students.asMap().entries.map(
        (entry) => [
          '${entry.key + 1}',
          entry.value.name,
          streamLabel(entry.value.stream, batchName: entry.value.batchName),
          '',
          entry.value.defaultFee == null
              ? ''
              : NumberFormat('#,##0').format(entry.value.defaultFee),
          '',
          '',
          '',
        ],
      ),
      ...List.generate(7, (_) => List.filled(8, '')),
    ];
    // Rows are exactly students + 7. LayoutBuilder supplies the precise space
    // left after the heading, so the final border never overflows the page.
    final rowHeight = tableHeight / cells.length;

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.black, width: 0.55),
      columnWidths: const {
        0: pw.FixedColumnWidth(25),
        1: pw.FlexColumnWidth(3.05),
        2: pw.FlexColumnWidth(1.3),
        3: pw.FlexColumnWidth(1.35),
        4: pw.FlexColumnWidth(0.96),
        5: pw.FlexColumnWidth(0.96),
        6: pw.FlexColumnWidth(0.96),
        7: pw.FlexColumnWidth(0.96),
      },
      children: cells.asMap().entries.map((entry) {
        final isHeader = entry.key == 0;
        return pw.TableRow(
          children: entry.value.asMap().entries.map((cell) {
            final isName = cell.key == 1;
            return pw.Container(
              height: rowHeight,
              alignment: isName ? pw.Alignment.centerLeft : pw.Alignment.center,
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 3,
                vertical: 2,
              ),
              child: pw.Text(
                cell.value,
                maxLines: 1,
                overflow: pw.TextOverflow.clip,
                style: isHeader ? headerStyle : bodyStyle,
              ),
            );
          }).toList(),
        );
      }).toList(),
    );
  }
}
