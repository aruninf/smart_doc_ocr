import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'src/metadata_extractor.dart';
import 'src/models/doc_metadata.dart';
import 'src/models/ocr_result.dart';
import 'src/ocr_service.dart';

export 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart'
    show TextRecognitionScript;

export 'src/metadata_extractor.dart';
export 'src/models/doc_metadata.dart';
export 'src/models/ocr_result.dart';
export 'src/ocr_queue_service.dart';
export 'src/ocr_service.dart';

/// High-level facade for running offline on-device OCR and smart metadata
/// extraction on images and multi-page PDFs.
class SmartDocOcr {
  const SmartDocOcr._();

  /// Scans an image or PDF [file] on-device and returns an [OcrResult]
  /// containing full extracted text and inferred [OcrExtractedMetadata].
  ///
  /// Set [includeThumbnail] to `true` to also capture page 1 of a PDF as PNG
  /// bytes in [OcrResult.thumbnailBytes].
  ///
  /// Pass [customRules], [customCategoryRules], [customIdPatterns], or
  /// [customIssuers] to tailor metadata extraction to your domain.
  static Future<OcrResult> scan(
    File file, {
    TextRecognitionScript script = TextRecognitionScript.latin,
    double maxRenderDimension = 2048,
    bool includeThumbnail = false,
    OcrProgressCallback? onProgress,
    bool Function()? isCancelled,
    List<DocTypeRule> customRules = const [],
    List<CategoryRule> customCategoryRules = const [],
    List<RegExp> customIdPatterns = const [],
    List<String> customIssuers = const [],
  }) async {
    final stopwatch = Stopwatch()..start();
    final service = OcrService(
      script: script,
      maxRenderDimension: maxRenderDimension,
    );

    try {
      final output = await service.extractTextDetailed(
        file,
        includeThumbnail: includeThumbnail,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );

      final fileName =
          file.uri.pathSegments.isNotEmpty ? file.uri.pathSegments.last : null;

      final metadata = OcrMetadataExtractor.extract(
        output.text,
        fallbackFileName: fileName,
        customDocTypeRules: customRules,
        customCategoryRules: customCategoryRules,
        customIdPatterns: customIdPatterns,
        customIssuers: customIssuers,
      );

      stopwatch.stop();
      return OcrResult(
        text: output.text,
        metadata: metadata,
        duration: stopwatch.elapsed,
        thumbnailBytes: output.thumbnailBytes,
        pageCount: output.pageCount,
        error: output.error,
      );
    } finally {
      await service.dispose();
    }
  }
}
