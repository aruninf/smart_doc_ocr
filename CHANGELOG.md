## 0.1.0

* Initial release of `smart_doc_ocr`.
* On-device image OCR (`jpg`, `jpeg`, `png`, `webp`, `bmp`, `heic`, `heif`) via Google ML Kit (`TextRecognitionScript` configurable).
* Bounded-memory multi-page PDF OCR via `pdfx` with sequential page rendering, automatic temp-file cleanup, cancellation support, and `(currentPage, totalPages)` progress callbacks.
* Pure-Dart heuristic `OcrMetadataExtractor` inferring `suggestedTitle`, `documentId` (Policy, Invoice, PAN, GSTIN, Aadhaar, etc.), `docType`, `category`, and `issuer`.
* Extensible `DocTypeRule` and `CategoryRule` support for domain-specific classification and custom ID regexes.
* Sequential FIFO `OcrQueueService` with `ValueNotifier<OcrQueueStatus>` for non-blocking background batch indexing.
* `SmartDocOcr.scan(...)` one-liner returning `OcrResult` (text, page count, duration, and extracted metadata).
