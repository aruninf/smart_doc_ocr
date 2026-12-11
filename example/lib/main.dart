import 'dart:io';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:smart_doc_ocr/smart_doc_ocr.dart';

void main() {
  runApp(const MaterialApp(home: SmartDocOcrExamplePage()));
}

class SmartDocOcrExamplePage extends StatefulWidget {
  const SmartDocOcrExamplePage({super.key});

  @override
  State<SmartDocOcrExamplePage> createState() => _SmartDocOcrExamplePageState();
}

class _SmartDocOcrExamplePageState extends State<SmartDocOcrExamplePage> {
  OcrResult? _result;
  String _progress = '';
  bool _isScanning = false;

  Future<void> _scanSampleFile(File file) async {
    setState(() {
      _isScanning = true;
      _progress = 'Starting OCR...';
    });

    final result = await SmartDocOcr.scan(
      file,
      includeThumbnail: true,
      onProgress: (page, total) {
        if (!mounted) return;
        setState(() => _progress = 'Scanning page $page of $total');
      },
      customRules: [
        DocTypeRule(
          docType: 'Medical Claim',
          category: 'Healthcare',
          keywords: ['claim form', 'hospitalization', 'discharge summary'],
          idPatterns: [RegExp(r'Claim\s*#?\s*:\s*([A-Z0-9\-]+)')],
        ),
      ],
    );

    if (!mounted) return;
    setState(() {
      _result = result;
      _isScanning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smart Doc OCR Example')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ElevatedButton(
              onPressed: _isScanning
                  ? null
                  : () => _scanSampleFile(File('/path/to/sample_policy.pdf')),
              child: const Text('Scan Document'),
            ),
            const SizedBox(height: 12),
            if (_isScanning) Text(_progress),
            if (_result != null) ...[
              Text('Title: ${_result!.metadata.suggestedTitle ?? '-'}'),
              Text('Type: ${_result!.metadata.docType ?? '-'}'),
              Text('ID: ${_result!.metadata.documentId ?? '-'}'),
              Text('Category: ${_result!.metadata.category ?? '-'}'),
              Text('Issuer: ${_result!.metadata.issuer ?? '-'}'),
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(_result!.text),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
