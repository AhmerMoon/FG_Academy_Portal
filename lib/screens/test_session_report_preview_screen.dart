import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../app_theme.dart';
import '../models/test_session_models.dart';
import '../utils/test_session_print_pdf.dart';
import '../utils/test_session_report_actions.dart';

class TestSessionReportPreviewScreen extends StatefulWidget {
  final Uint8List pngBytes;
  final String title;
  final String fileName;
  final TestSessionReportData reportData;

  const TestSessionReportPreviewScreen({
    super.key,
    required this.pngBytes,
    required this.title,
    required this.fileName,
    required this.reportData,
  });

  @override
  State<TestSessionReportPreviewScreen> createState() =>
      _TestSessionReportPreviewScreenState();
}

class _TestSessionReportPreviewScreenState
    extends State<TestSessionReportPreviewScreen> {
  bool _busy = false;
  TestSessionPdfMode _pdfMode = TestSessionPdfMode.fitOnePage;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      await saveOrShareTestSessionReport(
        widget.pngBytes,
        widget.fileName,
        widget.title,
      );
    } catch (error) {
      if (mounted) _message('Could not save/share PNG.\n$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print() async {
    setState(() => _busy = true);
    try {
      final bytes = await TestSessionPrintPdf.build(
        widget.reportData,
        mode: _pdfMode,
      );
      await Printing.layoutPdf(
        name: widget.fileName.replaceAll('.png', '.pdf'),
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (mounted) _message('Could not print report.\n$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePdf() async {
    setState(() => _busy = true);
    try {
      final bytes = await TestSessionPrintPdf.build(
        widget.reportData,
        mode: _pdfMode,
      );
      await Printing.sharePdf(
        bytes: bytes,
        filename: widget.fileName.replaceAll('.png', '.pdf'),
      );
    } catch (error) {
      if (mounted) _message('Could not share PDF.\n$error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
        backgroundColor: error ? AppTheme.danger : AppTheme.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFE4E8EC),
    appBar: AppBar(title: Text(widget.title)),
    body: Column(
      children: [
        Expanded(
          child: InteractiveViewer(
            minScale: 0.3,
            maxScale: 5,
            boundaryMargin: const EdgeInsets.all(160),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Image.memory(widget.pngBytes, fit: BoxFit.contain),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.description_outlined, size: 18),
                    const SizedBox(width: 8),
                    const Text('Print PDF:'),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButton<TestSessionPdfMode>(
                        isExpanded: true,
                        value: _pdfMode,
                        onChanged: _busy
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() => _pdfMode = value);
                                }
                              },
                        items: const [
                          DropdownMenuItem(
                            value: TestSessionPdfMode.fitOnePage,
                            child: Text('Fit to 1 page'),
                          ),
                          DropdownMenuItem(
                            value: TestSessionPdfMode.readablePages,
                            child: Text('Readable pages'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _print,
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Print PDF'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _sharePdf,
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Share PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _busy ? null : _share,
                    icon: _busy
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.share_outlined),
                    label: const Text('Save / Share PNG'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
