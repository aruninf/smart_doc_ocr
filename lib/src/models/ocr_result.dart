import 'dart:typed_data';
import 'doc_metadata.dart';

/// Preview data for the first page of a PDF document.
class PdfPreviewData {
  /// PNG-encoded thumbnail bytes of page 1, or `null` if unavailable.
  final Uint8List? thumbnailBytes;

  /// Total number of pages in the PDF document.
  final int pageCount;

  /// Creates a [PdfPreviewData] instance.
  const PdfPreviewData({
    this.thumbnailBytes,
    this.pageCount = 0,
  });
}

/// Combined result returned by [SmartDocOcr.scan].
class OcrResult {
  /// Full extracted text across all processed pages.
  final String text;

  /// Inferred structured metadata from [text] and optional filename.
  final OcrExtractedMetadata metadata;

  /// Total wall-clock duration of the OCR + extraction pipeline.
  final Duration duration;

  /// Optional first-page PNG thumbnail bytes (populated for PDFs when requested).
  final Uint8List? thumbnailBytes;

  /// Page count for PDFs (or `1` for images when non-empty).
  final int pageCount;

  /// Optional error message if scanning failed or the file could not be read.
  final String? error;

  /// Creates an [OcrResult].
  const OcrResult({
    required this.text,
    required this.metadata,
    required this.duration,
    this.thumbnailBytes,
    this.pageCount = 0,
    this.error,
  });

  /// Returns `true` if any non-whitespace OCR text was extracted.
  bool get hasText => text.trim().isNotEmpty;

  /// Returns `true` if an error occurred during scanning.
  bool get hasError => error != null && error!.isNotEmpty;
}
