import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';
import 'models/ocr_result.dart';

/// Callback invoked as each page of a document finishes OCR.
typedef OcrProgressCallback = void Function(int currentPage, int totalPages);

/// On-device OCR service supporting images and multi-page PDFs.
///
/// Uses Google ML Kit for text recognition and `pdfx` to render PDF pages
/// one-by-one into bounded-size temporary PNGs so memory stays low even on
/// large or high-DPI documents.
class OcrService {
  static const Set<String> _imageExtensions = {
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.bmp',
    '.heic',
    '.heif',
  };

  /// Script used by Google ML Kit's [TextRecognizer].
  final TextRecognitionScript script;

  /// Maximum width or height (in pixels) for rendered PDF pages during OCR.
  final double maxRenderDimension;

  TextRecognizer? _recognizer;
  bool _isDisposed = false;

  /// Creates an [OcrService].
  ///
  /// Defaults to [TextRecognitionScript.latin] and [maxRenderDimension] of
  /// `1600` pixels to prevent out-of-memory errors on high-DPI PDFs.
  OcrService({
    this.script = TextRecognitionScript.latin,
    this.maxRenderDimension = 1600,
  });

  TextRecognizer _getRecognizer() {
    _recognizer ??= TextRecognizer(script: script);
    return _recognizer!;
  }

  /// Returns `true` if [file] has a supported image or PDF extension.
  static bool isSupportedFile(File file) {
    final ext = _extensionOf(file.path);
    return ext == '.pdf' || _imageExtensions.contains(ext);
  }

  static String _extensionOf(String path) {
    final dotIndex = path.lastIndexOf('.');
    if (dotIndex == -1 || dotIndex == path.length - 1) return '';
    return path.substring(dotIndex).toLowerCase();
  }

  /// Computes a bounded render size for a PDF page while preserving aspect ratio.
  @visibleForTesting
  static ({double width, double height}) boundedRenderSize(
    double pageWidth,
    double pageHeight, {
    double maxDimension = 1600,
  }) {
    if (pageWidth <= 0 || pageHeight <= 0) {
      return (width: 1200, height: maxDimension);
    }
    final targetWidth = pageWidth * 2;
    final targetHeight = pageHeight * 2;
    final maxSide = targetWidth > targetHeight ? targetWidth : targetHeight;
    if (maxSide <= maxDimension) {
      return (width: targetWidth, height: targetHeight);
    }
    final scale = maxDimension / maxSide;
    return (width: targetWidth * scale, height: targetHeight * scale);
  }

  /// Extracts text from an image or PDF [file].
  ///
  /// Returns an empty string for unsupported files or if recognition fails.
  Future<String> extractText(
    File file, {
    OcrProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (_isDisposed || !await file.exists()) return '';

    final ext = _extensionOf(file.path);
    if (ext == '.pdf') {
      return extractTextFromPdf(
        file,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    }
    if (_imageExtensions.contains(ext)) {
      onProgress?.call(1, 1);
      return extractTextFromImage(file);
    }
    return '';
  }

  /// Runs on-device ML Kit OCR on a single image file.
  Future<String> extractTextFromImage(File imageFile) async {
    if (_isDisposed || !await imageFile.exists()) return '';
    try {
      final inputImage = InputImage.fromFilePath(imageFile.path);
      final recognized = await _getRecognizer().processImage(inputImage);
      return recognized.text.trim();
    } catch (e) {
      debugPrint('OcrService.extractTextFromImage error: $e');
      return '';
    }
  }

  /// Safely renders page 1 of [pdfFile] for UI preview without crashing on errors.
  Future<PdfPreviewData> renderPdfFirstPage(
    File pdfFile, {
    double maxDimension = 1000,
  }) async {
    if (_isDisposed || !await pdfFile.exists()) {
      return const PdfPreviewData();
    }
    PdfDocument? document;
    PdfPage? page;
    try {
      document = await PdfDocument.openFile(pdfFile.path);
      final totalPages = document.pagesCount;
      if (totalPages == 0) {
        return const PdfPreviewData(pageCount: 0);
      }
      page = await document.getPage(1);
      final size = boundedRenderSize(
        page.width,
        page.height,
        maxDimension: maxDimension,
      );
      final rendered = await page.render(
        width: size.width,
        height: size.height,
        format: PdfPageImageFormat.png,
        backgroundColor: '#FFFFFF',
      );
      return PdfPreviewData(
        thumbnailBytes: rendered?.bytes,
        pageCount: totalPages,
      );
    } catch (e) {
      debugPrint('OcrService.renderPdfFirstPage error: $e');
      return const PdfPreviewData();
    } finally {
      if (page != null) {
        try {
          await page.close();
        } catch (_) {}
      }
      if (document != null) {
        try {
          await document.close();
        } catch (_) {}
      }
    }
  }

  /// Renders each page of [pdfFile] sequentially to a temporary PNG and runs OCR.
  Future<String> extractTextFromPdf(
    File pdfFile, {
    OcrProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (_isDisposed || !await pdfFile.exists()) return '';

    PdfDocument? document;
    final buffer = StringBuffer();
    Directory? tempDir;

    try {
      document = await PdfDocument.openFile(pdfFile.path);
      final totalPages = document.pagesCount;
      if (totalPages == 0) return '';

      tempDir = await getTemporaryDirectory();

      for (var pageNumber = 1; pageNumber <= totalPages; pageNumber++) {
        if (_isDisposed || (isCancelled?.call() ?? false)) {
          break;
        }

        PdfPage? page;
        File? tempImageFile;
        try {
          page = await document.getPage(pageNumber);
          final size = boundedRenderSize(
            page.width,
            page.height,
            maxDimension: maxRenderDimension,
          );
          final rendered = await page.render(
            width: size.width,
            height: size.height,
            format: PdfPageImageFormat.png,
            backgroundColor: '#FFFFFF',
          );

          if (rendered != null && rendered.bytes.isNotEmpty) {
            final stamp = DateTime.now().microsecondsSinceEpoch;
            tempImageFile = File(
              '${tempDir.path}${Platform.pathSeparator}ocr_p${pageNumber}_$stamp.png',
            );
            await tempImageFile.writeAsBytes(rendered.bytes, flush: true);

            final pageText = await extractTextFromImage(tempImageFile);
            if (pageText.isNotEmpty) {
              if (buffer.isNotEmpty) {
                buffer.writeln();
                buffer.writeln();
              }
              if (totalPages > 1) {
                buffer.writeln('--- Page $pageNumber ---');
              }
              buffer.write(pageText);
            }
          }
        } catch (e) {
          debugPrint('OcrService PDF page $pageNumber error: $e');
        } finally {
          if (page != null) {
            await page.close();
          }
          if (tempImageFile != null && await tempImageFile.exists()) {
            try {
              await tempImageFile.delete();
            } catch (_) {}
          }
        }

        onProgress?.call(pageNumber, totalPages);
        // Yield to the event loop so UI animations stay smooth.
        await Future<void>.delayed(Duration.zero);
      }
    } catch (e) {
      debugPrint('OcrService.extractTextFromPdf error: $e');
    } finally {
      if (document != null) {
        await document.close();
      }
    }

    return buffer.toString().trim();
  }

  /// Releases the underlying ML Kit recognizer.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    await _recognizer?.close();
    _recognizer = null;
  }
}
