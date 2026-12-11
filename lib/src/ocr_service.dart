import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';
import 'models/ocr_result.dart';

/// Callback invoked as each page of a document finishes OCR.
typedef OcrProgressCallback = void Function(int currentPage, int totalPages);

enum _DetectedFileKind { pdf, image, unsupported }

/// Detailed output from [OcrService.extractTextDetailed].
class OcrExtractionOutput {
  /// Extracted OCR text across all processed pages.
  final String text;

  /// Number of pages processed (or total pages in the PDF, `1` for images).
  final int pageCount;

  /// Optional first-page PNG bytes when `includeThumbnail` is `true` for PDFs.
  final Uint8List? thumbnailBytes;

  /// Non-null when the file could not be read, is unsupported, or OCR failed.
  final String? error;

  /// Creates an [OcrExtractionOutput].
  const OcrExtractionOutput({
    required this.text,
    this.pageCount = 0,
    this.thumbnailBytes,
    this.error,
  });
}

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

  static const Set<String> _heifBrands = {
    'heic',
    'heix',
    'hevc',
    'hevx',
    'mif1',
    'msf1',
    'heim',
    'heis',
  };

  /// Minimum rendered side (in pixels) for PDF pages so small-point-size PDFs
  /// remain legible to ML Kit.
  static const double _defaultMinPdfRenderDimension = 1200;

  /// Script used by Google ML Kit's [TextRecognizer].
  final TextRecognitionScript script;

  /// Maximum width or height (in pixels) for rendered PDF pages during OCR.
  final double maxRenderDimension;

  TextRecognizer? _recognizer;
  bool _isDisposed = false;
  int _activeOps = 0;
  int _tempCounter = 0;
  Completer<void>? _idleCompleter;

  /// Creates an [OcrService].
  ///
  /// Defaults to [TextRecognitionScript.latin] and [maxRenderDimension] of
  /// `2048` pixels for sharp text recognition without out-of-memory errors.
  OcrService({
    this.script = TextRecognitionScript.latin,
    this.maxRenderDimension = 2048,
  });

  TextRecognizer _getRecognizer() {
    _recognizer ??= TextRecognizer(script: script);
    return _recognizer!;
  }

  void _beginOp() {
    _activeOps++;
  }

  void _endOp() {
    _activeOps--;
    if (_activeOps <= 0) {
      _activeOps = 0;
      _idleCompleter?.complete();
      _idleCompleter = null;
    }
  }

  /// Returns `true` if [file] has a supported image or PDF extension.
  static bool isSupportedFile(File file) {
    final ext = _extensionOf(file.path);
    return ext == '.pdf' || _imageExtensions.contains(ext);
  }

  static String _extensionOf(String path) {
    final cleanPath = path.split('?').first;
    final dotIndex = cleanPath.lastIndexOf('.');
    final sepIndex = cleanPath.lastIndexOf(RegExp(r'[/\\]'));
    if (dotIndex == -1 || dotIndex == cleanPath.length - 1) return '';
    if (sepIndex > dotIndex) return '';
    return cleanPath.substring(dotIndex).toLowerCase();
  }

  /// Normalizes `file://` URI paths into local [File] instances when needed.
  static Future<File> _resolveFile(File file) async {
    if (await file.exists()) return file;
    if (file.path.startsWith('file://')) {
      try {
        final uriFile = File.fromUri(Uri.parse(file.path));
        if (await uriFile.exists()) return uriFile;
      } catch (_) {}
    }
    return file;
  }

  /// Detects file type by extension first, then falls back to magic bytes
  /// for extensionless or renamed files (common in Android/iOS temp caches).
  static Future<_DetectedFileKind> _detectFileKind(File file) async {
    final ext = _extensionOf(file.path);
    if (ext == '.pdf') return _DetectedFileKind.pdf;
    if (_imageExtensions.contains(ext)) return _DetectedFileKind.image;

    try {
      final raf = await file.open();
      try {
        final header = await raf.read(16);
        if (header.length >= 5 &&
            header[0] == 0x25 && // %
            header[1] == 0x50 && // P
            header[2] == 0x44 && // D
            header[3] == 0x46 && // F
            header[4] == 0x2D) {
          return _DetectedFileKind.pdf;
        }
        // JPEG: FF D8 FF
        if (header.length >= 3 &&
            header[0] == 0xFF &&
            header[1] == 0xD8 &&
            header[2] == 0xFF) {
          return _DetectedFileKind.image;
        }
        // PNG: 89 50 4E 47 0D 0A 1A 0A
        if (header.length >= 8 &&
            header[0] == 0x89 &&
            header[1] == 0x50 &&
            header[2] == 0x4E &&
            header[3] == 0x47) {
          return _DetectedFileKind.image;
        }
        // WebP: RIFF....WEBP
        if (header.length >= 12 &&
            header[0] == 0x52 &&
            header[1] == 0x49 &&
            header[2] == 0x46 &&
            header[3] == 0x46 &&
            header[8] == 0x57 &&
            header[9] == 0x45 &&
            header[10] == 0x42 &&
            header[11] == 0x50) {
          return _DetectedFileKind.image;
        }
        // BMP: BM
        if (header.length >= 2 && header[0] == 0x42 && header[1] == 0x4D) {
          return _DetectedFileKind.image;
        }
        // HEIC/HEIF: ....ftyp<brand>
        if (header.length >= 12 &&
            header[4] == 0x66 && // f
            header[5] == 0x74 && // t
            header[6] == 0x79 && // y
            header[7] == 0x70) {
          final brand = String.fromCharCodes(header.sublist(8, 12));
          if (_heifBrands.contains(brand)) {
            return _DetectedFileKind.image;
          }
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}

    return _DetectedFileKind.unsupported;
  }

  /// Computes a bounded render size for a PDF page while preserving aspect ratio.
  ///
  /// When [minDimension] is provided and positive, small pages are scaled up
  /// so their longest side is at least `min(minDimension, maxDimension)`.
  @visibleForTesting
  static ({double width, double height}) boundedRenderSize(
    double pageWidth,
    double pageHeight, {
    double maxDimension = 1600,
    double minDimension = 0,
  }) {
    if (pageWidth <= 0 || pageHeight <= 0) {
      return (width: 1200, height: maxDimension);
    }
    var targetWidth = pageWidth * 2;
    var targetHeight = pageHeight * 2;
    var maxSide = targetWidth > targetHeight ? targetWidth : targetHeight;

    if (minDimension > 0 && maxSide < minDimension) {
      final effectiveMin =
          minDimension <= maxDimension ? minDimension : maxDimension;
      final upScale = effectiveMin / maxSide;
      targetWidth *= upScale;
      targetHeight *= upScale;
      maxSide = effectiveMin;
    }

    if (maxSide > maxDimension) {
      final scale = maxDimension / maxSide;
      targetWidth *= scale;
      targetHeight *= scale;
    }

    return (
      width: targetWidth.roundToDouble().clamp(32, maxDimension),
      height: targetHeight.roundToDouble().clamp(32, maxDimension),
    );
  }

  /// Extracts text from an image or PDF [file].
  ///
  /// Returns an empty string for unsupported files or if recognition fails.
  /// Use [extractTextDetailed] when you also need error diagnostics, page count,
  /// or a first-page PDF thumbnail in a single pass.
  Future<String> extractText(
    File file, {
    OcrProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    final detailed = await extractTextDetailed(
      file,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    return detailed.text;
  }

  /// Extracts text from an image or PDF [file] along with page count,
  /// optional first-page PDF thumbnail, and any error message.
  Future<OcrExtractionOutput> extractTextDetailed(
    File file, {
    bool includeThumbnail = false,
    OcrProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (_isDisposed) {
      return const OcrExtractionOutput(
        text: '',
        error: 'OcrService has been disposed',
      );
    }

    final resolved = await _resolveFile(file);
    if (!await resolved.exists()) {
      return OcrExtractionOutput(
        text: '',
        error: 'File does not exist: ${file.path}',
      );
    }

    final kind = await _detectFileKind(resolved);
    switch (kind) {
      case _DetectedFileKind.pdf:
        return _extractFromPdfDetailed(
          resolved,
          includeThumbnail: includeThumbnail,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
      case _DetectedFileKind.image:
        onProgress?.call(1, 1);
        final result = await _extractFromImageDetailed(resolved);
        return OcrExtractionOutput(
          text: result.text,
          pageCount: result.error == null ? 1 : 0,
          error: result.error,
        );
      case _DetectedFileKind.unsupported:
        return OcrExtractionOutput(
          text: '',
          error: 'Unsupported file format: ${resolved.path}',
        );
    }
  }

  /// Runs on-device ML Kit OCR on a single image file.
  Future<String> extractTextFromImage(File imageFile) async {
    final result = await _extractFromImageDetailed(imageFile);
    return result.text;
  }

  Future<({String text, String? error})> _extractFromImageDetailed(
    File imageFile,
  ) async {
    if (_isDisposed) {
      return (text: '', error: 'OcrService has been disposed');
    }
    final resolved = await _resolveFile(imageFile);
    if (!await resolved.exists()) {
      return (text: '', error: 'Image file does not exist: ${imageFile.path}');
    }

    _beginOp();
    try {
      final inputImage = InputImage.fromFilePath(resolved.path);
      final recognized = await _getRecognizer().processImage(inputImage);
      return (text: recognized.text.trim(), error: null);
    } catch (e) {
      debugPrint('OcrService.extractTextFromImage error: $e');
      return (text: '', error: 'Image OCR failed: $e');
    } finally {
      _endOp();
    }
  }

  /// Safely renders page 1 of [pdfFile] for UI preview without crashing on errors.
  Future<PdfPreviewData> renderPdfFirstPage(
    File pdfFile, {
    double maxDimension = 1000,
  }) async {
    if (_isDisposed) return const PdfPreviewData();
    final resolved = await _resolveFile(pdfFile);
    if (!await resolved.exists()) return const PdfPreviewData();

    PdfDocument? document;
    PdfPage? page;
    try {
      document = await PdfDocument.openFile(resolved.path);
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
    final detailed = await _extractFromPdfDetailed(
      pdfFile,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    return detailed.text;
  }

  Future<OcrExtractionOutput> _extractFromPdfDetailed(
    File pdfFile, {
    bool includeThumbnail = false,
    OcrProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (_isDisposed) {
      return const OcrExtractionOutput(
        text: '',
        error: 'OcrService has been disposed',
      );
    }
    final resolved = await _resolveFile(pdfFile);
    if (!await resolved.exists()) {
      return OcrExtractionOutput(
        text: '',
        error: 'PDF file does not exist: ${pdfFile.path}',
      );
    }

    PdfDocument? document;
    final buffer = StringBuffer();
    Directory? tempDir;
    Uint8List? thumbnailBytes;
    var totalPages = 0;
    String? firstError;

    try {
      document = await PdfDocument.openFile(resolved.path);
      totalPages = document.pagesCount;
      if (totalPages == 0) {
        return const OcrExtractionOutput(
          text: '',
          pageCount: 0,
          error: 'PDF has 0 pages',
        );
      }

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
            minDimension: _defaultMinPdfRenderDimension,
          );
          final rendered = await page.render(
            width: size.width,
            height: size.height,
            format: PdfPageImageFormat.png,
            backgroundColor: '#FFFFFF',
          );

          if (pageNumber == 1 && includeThumbnail && rendered != null) {
            thumbnailBytes = rendered.bytes;
          }

          if (_isDisposed || (isCancelled?.call() ?? false)) {
            break;
          }

          if (rendered != null && rendered.bytes.isNotEmpty) {
            final stamp = DateTime.now().microsecondsSinceEpoch;
            final seq = _tempCounter++;
            tempImageFile = File(
              '${tempDir.path}${Platform.pathSeparator}ocr_p${pageNumber}_${seq}_$stamp.png',
            );
            await tempImageFile.writeAsBytes(rendered.bytes, flush: true);

            final pageResult = await _extractFromImageDetailed(tempImageFile);
            if (pageResult.error != null) {
              firstError ??= 'Page $pageNumber: ${pageResult.error}';
            }
            if (pageResult.text.isNotEmpty) {
              if (buffer.isNotEmpty) {
                buffer.writeln();
                buffer.writeln();
              }
              if (totalPages > 1) {
                buffer.writeln('--- Page $pageNumber ---');
              }
              buffer.write(pageResult.text);
            }
          }
        } catch (e) {
          debugPrint('OcrService PDF page $pageNumber error: $e');
          firstError ??= 'Page $pageNumber failed: $e';
        } finally {
          if (page != null) {
            try {
              await page.close();
            } catch (_) {}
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
      firstError ??= 'Failed to open PDF: $e';
    } finally {
      if (document != null) {
        try {
          await document.close();
        } catch (_) {}
      }
    }

    final text = buffer.toString().trim();
    return OcrExtractionOutput(
      text: text,
      pageCount: totalPages,
      thumbnailBytes: thumbnailBytes,
      // Only report an error if no text could be extracted at all, or if opening failed.
      error: text.isEmpty ? firstError : null,
    );
  }

  /// Releases the underlying ML Kit recognizer after any in-flight OCR finishes.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    if (_activeOps > 0) {
      _idleCompleter ??= Completer<void>();
      await _idleCompleter!.future;
    }
    await _recognizer?.close();
    _recognizer = null;
  }
}
