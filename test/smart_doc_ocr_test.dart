import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_doc_ocr/smart_doc_ocr.dart';

class _FakeOcrService extends OcrService {
  final Map<String, String> responses;

  _FakeOcrService(this.responses);

  @override
  Future<String> extractText(
    File file, {
    OcrProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call(1, 1);
    return responses[file.path] ?? '';
  }
}

void main() {
  group('OcrMetadataExtractor', () {
    test('extracts policy metadata, ID, category, and issuer', () {
      const sample = '''
      BAJAJ ALLIANZ GENERAL INSURANCE
      Motor Insurance Policy Schedule
      Policy No: OG-24-1101-1801-00012345
      Policyholder: Arun Kumar
      Sum Assured: INR 5,00,000
      Premium: INR 12,450
      ''';

      final meta = OcrMetadataExtractor.extract(sample);

      expect(meta.hasAny, isTrue);
      expect(meta.docType, 'Policy');
      expect(meta.category, 'Insurance');
      expect(meta.issuer, 'Bajaj Allianz');
      expect(meta.documentId, 'OG-24-1101-1801-00012345');
      expect(meta.suggestedTitle, 'BAJAJ ALLIANZ GENERAL INSURANCE');
    });

    test('extracts Indian PAN, GSTIN, and Aadhaar formats', () {
      final panMeta = OcrMetadataExtractor.extract(
        'Income Tax Department\nPermanent Account Number\nABCDE1234F',
      );
      expect(panMeta.docType, 'ID Card');
      expect(panMeta.category, 'Tax');
      expect(panMeta.issuer, 'Income Tax Department');
      expect(panMeta.documentId, 'ABCDE1234F');

      final gstMeta = OcrMetadataExtractor.extract(
        'Tax Invoice\nInvoice No: INV-2026-009\nGSTIN: 27ABCDE1234F1Z5\nSubtotal: 1000',
      );
      expect(gstMeta.docType, 'Invoice');
      expect(gstMeta.documentId, 'INV-2026-009');

      final aadhaarMeta = OcrMetadataExtractor.extract(
        'Government of India\nUIDAI\nAadhaar\n1234 5678 9012',
      );
      expect(aadhaarMeta.docType, 'ID Card');
      expect(aadhaarMeta.issuer, 'UIDAI');
      expect(aadhaarMeta.documentId, '1234 5678 9012');
    });

    test('supports custom DocTypeRule and custom ID patterns', () {
      const claimText = '''
      Apollo Hospital
      Discharge Summary & Claim Form
      Hospitalization dates: 01/10/2026 - 05/10/2026
      Claim # CLM-998877
      ''';

      final meta = OcrMetadataExtractor.extract(
        claimText,
        customDocTypeRules: [
          DocTypeRule(
            docType: 'Medical Claim',
            category: 'Healthcare',
            keywords: ['claim form', 'hospitalization', 'discharge summary'],
            idPatterns: [RegExp(r'Claim\s*#?\s*:?\s*([A-Z0-9\-]+)')],
          ),
        ],
        customIssuers: ['Apollo Hospital'],
      );

      expect(meta.docType, 'Medical Claim');
      expect(meta.documentId, 'CLM-998877');
      expect(meta.issuer, 'Apollo Hospital');
    });

    test('falls back to cleaned filename when OCR text is empty', () {
      final meta = OcrMetadataExtractor.extract(
        '   ',
        fallbackFileName: 'home_electricity_bill_oct.pdf',
      );
      expect(meta.suggestedTitle, 'home electricity bill oct');
      expect(meta.docType, isNull);
    });

    test('avoids substring false positives like LIC in electricity/municipal',
        () {
      const billText = '''
      Municipal Corp Electricity Bill
      From: 01/10/2026
      Phone No: 9876543210
      Consumer No: EL-2026-4455
      Billing Period: Oct 2026
      kWh: 320
      ''';

      final meta = OcrMetadataExtractor.extract(billText);
      expect(meta.docType, 'Utility Bill');
      expect(meta.category, 'Home');
      expect(meta.issuer, 'Municipal Corp');
      expect(meta.documentId, 'EL-2026-4455');
    });

    test('supports non-Latin titles and custom IDs without digits', () {
      const hindiText = '''
      बिजली का बिल
      Ref: ALPHA-DOC
      ''';

      final meta = OcrMetadataExtractor.extract(
        hindiText,
        customIdPatterns: [RegExp(r'Ref:\s*([A-Z\-]+)')],
      );
      expect(meta.suggestedTitle, 'बिजली का बिल');
      expect(meta.documentId, 'ALPHA-DOC');
    });
  });

  group('OcrService helpers', () {
    test('isSupportedFile accepts images and PDFs case-insensitively', () {
      expect(OcrService.isSupportedFile(File('scan.PDF')), isTrue);
      expect(OcrService.isSupportedFile(File('photo.jpg')), isTrue);
      expect(OcrService.isSupportedFile(File('photo.HEIC')), isTrue);
      expect(OcrService.isSupportedFile(File('notes.txt')), isFalse);
      expect(OcrService.isSupportedFile(File('no_extension')), isFalse);
    });

    test('boundedRenderSize caps dimensions while preserving aspect ratio', () {
      final small = OcrService.boundedRenderSize(300, 400);
      expect(small.width, 600);
      expect(small.height, 800);

      final upscaled = OcrService.boundedRenderSize(
        200,
        300,
        maxDimension: 2048,
        minDimension: 1200,
      );
      expect(upscaled.width, 800);
      expect(upscaled.height, 1200);

      final large = OcrService.boundedRenderSize(1200, 1600);
      expect(large.height, 1600);
      expect(large.width, 1200);

      final invalid = OcrService.boundedRenderSize(0, -10);
      expect(invalid.width, 1200);
      expect(invalid.height, 1600);
    });

    test('extractTextDetailed reports errors for missing and unsupported files',
        () async {
      final service = OcrService();
      addTearDown(service.dispose);

      final missing = await service.extractTextDetailed(
        File('/tmp/definitely_missing_file_12345.pdf'),
      );
      expect(missing.text, isEmpty);
      expect(missing.error, contains('does not exist'));

      final tempDir = Directory.systemTemp.createTempSync('smart_doc_ocr_test');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final txtFile = File('${tempDir.path}/notes.txt')
        ..writeAsStringSync('hello world');

      final unsupported = await service.extractTextDetailed(txtFile);
      expect(unsupported.text, isEmpty);
      expect(unsupported.error, contains('Unsupported file format'));
    });
  });

  group('OcrQueueService', () {
    test('processes enqueued items sequentially and emits metadata', () async {
      final results = <OcrQueueResult<String>>[];
      final fakeService = _FakeOcrService({
        '/tmp/invoice.png': 'Tax Invoice\nInvoice No: INV-42\nSubtotal: 500',
        '/tmp/policy.pdf': 'Insurance Policy\nPolicy No: POL-7788',
      });

      final queue = OcrQueueService<String>(
        ocrService: fakeService,
        onCompleted: (result) async {
          results.add(result);
        },
      );

      queue.enqueue(
        OcrQueueItem(
          payload: 'doc-1',
          title: 'Invoice',
          file: File('/tmp/invoice.png'),
        ),
      );
      queue.enqueue(
        OcrQueueItem(
          payload: 'doc-2',
          title: 'Policy',
          file: File('/tmp/policy.pdf'),
        ),
      );
      // Unsupported file should be ignored.
      queue.enqueue(
        OcrQueueItem(
          payload: 'doc-3',
          title: 'Ignored',
          file: File('/tmp/readme.txt'),
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(results, hasLength(2));
      expect(results[0].payload, 'doc-1');
      expect(results[0].metadata.docType, 'Invoice');
      expect(results[0].metadata.documentId, 'INV-42');
      expect(results[1].payload, 'doc-2');
      expect(results[1].metadata.docType, 'Policy');
      expect(results[1].metadata.documentId, 'POL-7788');
      expect(queue.status.value.isProcessing, isFalse);

      await queue.dispose();
    });

    test('notifies onFailed for empty OCR results without stalling queue',
        () async {
      final results = <OcrQueueResult<String>>[];
      final failures = <String>[];
      final fakeService = _FakeOcrService({
        '/tmp/blank.png': '',
        '/tmp/invoice.png': 'Tax Invoice\nInvoice No: INV-99',
      });

      final queue = OcrQueueService<String>(
        ocrService: fakeService,
        onCompleted: (result) async {
          results.add(result);
        },
        onFailed: (item, reason) {
          failures.add('${item.payload}:$reason');
        },
      );

      queue.enqueue(
        OcrQueueItem(
          payload: 'doc-blank',
          title: 'Blank',
          file: File('/tmp/blank.png'),
        ),
      );
      queue.enqueue(
        OcrQueueItem(
          payload: 'doc-ok',
          title: 'Invoice',
          file: File('/tmp/invoice.png'),
        ),
      );

      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(failures, hasLength(1));
      expect(failures.first, contains('doc-blank'));
      expect(results, hasLength(1));
      expect(results.first.payload, 'doc-ok');

      await queue.dispose();
    });
  });
}
