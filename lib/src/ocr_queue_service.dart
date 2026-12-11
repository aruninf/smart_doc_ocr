import 'dart:collection';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'metadata_extractor.dart';
import 'models/doc_metadata.dart';
import 'ocr_service.dart';

/// Live status snapshot emitted by [OcrQueueService.status].
class OcrQueueStatus {
  /// Whether a document is currently being processed.
  final bool isProcessing;

  /// Title of the document currently being scanned, if any.
  final String? activeDocumentTitle;

  /// Current page index (1-based) of the active document.
  final int currentPage;

  /// Total pages in the active document.
  final int totalPages;

  /// Number of remaining jobs waiting in the queue.
  final int pendingCount;

  /// Creates an [OcrQueueStatus].
  const OcrQueueStatus({
    this.isProcessing = false,
    this.activeDocumentTitle,
    this.currentPage = 0,
    this.totalPages = 0,
    this.pendingCount = 0,
  });

  /// Idle state with no active or pending jobs.
  static const idle = OcrQueueStatus();
}

/// Input job submitted to [OcrQueueService.enqueue].
class OcrQueueItem<T> {
  /// Arbitrary caller payload (e.g. a document ID or model).
  final T payload;

  /// Display title shown in [OcrQueueStatus.activeDocumentTitle].
  final String title;

  /// Local image or PDF file to process.
  final File file;

  /// Creates an [OcrQueueItem].
  const OcrQueueItem({
    required this.payload,
    required this.title,
    required this.file,
  });
}

/// Output delivered to [OcrQueueService] `onCompleted` callback.
class OcrQueueResult<T> {
  /// Original payload from the [OcrQueueItem].
  final T payload;

  /// Full extracted OCR text.
  final String text;

  /// Structured metadata inferred from [text].
  final OcrExtractedMetadata metadata;

  /// Creates an [OcrQueueResult].
  const OcrQueueResult({
    required this.payload,
    required this.text,
    required this.metadata,
  });
}

/// Sequential FIFO background OCR queue so PDF/image indexing never blocks
/// uploads or freezes the UI.
class OcrQueueService<T> {
  final OcrService _ocrService;
  final bool _ownsOcrService;
  final Future<void> Function(OcrQueueResult<T> result) _onCompleted;
  final void Function(OcrQueueItem<T> item, String reason)? _onFailed;
  final bool _emitEmptyResults;
  final Queue<OcrQueueItem<T>> _queue = Queue<OcrQueueItem<T>>();

  /// Observable status notifier for building live progress indicators.
  final ValueNotifier<OcrQueueStatus> status = ValueNotifier<OcrQueueStatus>(
    OcrQueueStatus.idle,
  );

  bool _isRunning = false;
  bool _isDisposed = false;

  /// Creates an [OcrQueueService].
  ///
  /// Provide an existing [ocrService] to share a single ML Kit recognizer, or
  /// omit it to let the queue manage its own [OcrService] lifecycle.
  ///
  /// Set [emitEmptyResults] to `true` to invoke [onCompleted] even when a
  /// document yields no text, or provide [onFailed] to be notified when a job
  /// produces no text or throws.
  OcrQueueService({
    OcrService? ocrService,
    required Future<void> Function(OcrQueueResult<T> result) onCompleted,
    void Function(OcrQueueItem<T> item, String reason)? onFailed,
    bool emitEmptyResults = false,
  })  : _ocrService = ocrService ?? OcrService(),
        _ownsOcrService = ocrService == null,
        _onCompleted = onCompleted,
        _onFailed = onFailed,
        _emitEmptyResults = emitEmptyResults;

  /// Adds an [item] to the background OCR queue.
  ///
  /// Unsupported files or calls after [dispose] are safely ignored.
  void enqueue(OcrQueueItem<T> item) {
    if (_isDisposed || !OcrService.isSupportedFile(item.file)) return;
    _queue.add(item);
    _emitPendingCount();
    if (!_isRunning) {
      _processNext();
    }
  }

  void _emitPendingCount() {
    if (_isDisposed) return;
    final current = status.value;
    status.value = OcrQueueStatus(
      isProcessing: current.isProcessing,
      activeDocumentTitle: current.activeDocumentTitle,
      currentPage: current.currentPage,
      totalPages: current.totalPages,
      pendingCount: _queue.length,
    );
  }

  Future<void> _processNext() async {
    if (_isRunning || _isDisposed) return;
    _isRunning = true;

    try {
      while (_queue.isNotEmpty && !_isDisposed) {
        final job = _queue.removeFirst();
        status.value = OcrQueueStatus(
          isProcessing: true,
          activeDocumentTitle: job.title,
          currentPage: 0,
          totalPages: 0,
          pendingCount: _queue.length,
        );

        var extracted = '';
        String? failureReason;
        try {
          extracted = await _ocrService.extractText(
            job.file,
            isCancelled: () => _isDisposed,
            onProgress: (currentPage, totalPages) {
              if (_isDisposed) return;
              status.value = OcrQueueStatus(
                isProcessing: true,
                activeDocumentTitle: job.title,
                currentPage: currentPage,
                totalPages: totalPages,
                pendingCount: _queue.length,
              );
            },
          );
        } catch (e) {
          debugPrint('OcrQueueService extractText error: $e');
          failureReason = e.toString();
        }

        if (!_isDisposed && (extracted.isNotEmpty || _emitEmptyResults)) {
          final metadata = OcrMetadataExtractor.extract(
            extracted,
            fallbackFileName: job.title,
          );
          try {
            await _onCompleted(
              OcrQueueResult<T>(
                payload: job.payload,
                text: extracted,
                metadata: metadata,
              ),
            );
          } catch (e) {
            debugPrint('OcrQueueService onCompleted error: $e');
          }
        } else if (!_isDisposed && extracted.isEmpty) {
          _onFailed?.call(job, failureReason ?? 'No text extracted');
        }
      }
    } finally {
      _isRunning = false;
      if (!_isDisposed) {
        status.value = OcrQueueStatus.idle;
      }
    }
  }

  /// Cancels pending jobs and disposes the status notifier (and owned [OcrService]).
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _queue.clear();
    status.dispose();
    if (_ownsOcrService) {
      await _ocrService.dispose();
    }
  }
}
