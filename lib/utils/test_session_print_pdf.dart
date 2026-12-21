import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/test_session_models.dart';

enum TestSessionPdfMode { fitOnePage, readablePages }

class TestSessionPrintPdf {
  TestSessionPrintPdf._();

  static Future<Uint8List> build(
    TestSessionReportData data, {
    required TestSessionPdfMode mode,
  }) async {
    final pdf = pw.Document();
    final rows = [...data.rows]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (mode == TestSessionPdfMode.fitOnePage) {
      pdf.addPage(_page(data, rows, 0, fit: true));
    } else {
      const pageSize = 27;
      if (rows.isEmpty) pdf.addPage(_page(data, const [], 0, fit: false));
      for (var start = 0; start < rows.length; start += pageSize) {
        pdf.addPage(
          _page(
            data,
            rows.skip(start).take(pageSize).toList(),
            start,
            fit: false,
          ),
        );
      }
    }
    return pdf.save();
  }

  static pw.Page _page(
    TestSessionReportData data,
    List<TestSessionReportRow> rows,
    int offset, {
    required bool fit,
  }) {
    const availableTableHeight = 690.0;
    final rowHeight = fit
        ? (availableTableHeight / (rows.length + 1)).clamp(5.0, 24.0)
        : 20.0;
    final fontSize = fit ? (rowHeight - 3).clamp(4.0, 9.0) : 9.0;
    final headers = [
      '#',
      'Student Name',
      for (final column in data.columns)
        '${column.label}${column.maxMarks == null ? '' : ' /${_number(column.maxMarks!)}'}',
    ];
    final values = [
      headers,
      for (var index = 0; index < rows.length; index++)
        [
          '${offset + index + 1}',
          rows[index].name,
          for (final column in data.columns)
            rows[index].cells[column.key]?.replaceAll('—', '-') ?? '-',
        ],
    ];
    final widths = <int, pw.TableColumnWidth>{
      0: const pw.FixedColumnWidth(25),
      1: const pw.FlexColumnWidth(2.5),
      for (var index = 0; index < data.columns.length; index++)
        index + 2: const pw.FlexColumnWidth(1),
    };
    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(20),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text(
            'FGEIs ECC WAH',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            '${data.batchName} - Test ${data.testNo} - ${data.title}',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 3),
          pw.Text(
            '${data.testDate == null ? '' : 'Date: ${DateFormat('dd MMM yyyy').format(data.testDate!)}  |  '}'
            '${data.completedSubjects}/${data.requiredSubjects} subjects finalized'
            '${data.incomplete ? '  |  INCOMPLETE' : ''}',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 10),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.black, width: 0.55),
            columnWidths: widths,
            children: [
              for (var rowIndex = 0; rowIndex < values.length; rowIndex++)
                pw.TableRow(
                  children: [
                    for (
                      var colIndex = 0;
                      colIndex < values[rowIndex].length;
                      colIndex++
                    )
                      pw.Container(
                        height: rowHeight,
                        padding: const pw.EdgeInsets.symmetric(horizontal: 2),
                        alignment: colIndex == 1
                            ? pw.Alignment.centerLeft
                            : pw.Alignment.center,
                        child: pw.Text(
                          values[rowIndex][colIndex],
                          maxLines: 1,
                          overflow: pw.TextOverflow.clip,
                          style: pw.TextStyle(
                            fontSize: fontSize,
                            fontWeight: rowIndex == 0
                                ? pw.FontWeight.bold
                                : pw.FontWeight.normal,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            'A = Absent   |   - = Not entered / not applicable',
            style: const pw.TextStyle(fontSize: 8),
          ),
        ],
      ),
    );
  }

  static String _number(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
}
