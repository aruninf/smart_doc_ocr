## 0.2.0

* Added magic-byte file type detection (PDF, JPEG, PNG, WebP, BMP, HEIC/HEIF) and `file://` URI resolution in `OcrService` so extensionless cached files are no longer skipped.
* Raised default `maxRenderDimension` to `2048` and added minimum render scaling (`1200 px`) for small-point-size PDFs to improve ML Kit legibility.
* Added `OcrService.extractTextDetailed` and `OcrResult.error` / `OcrResult.hasError` for error visibility, and avoided opening PDFs twice when `includeThumbnail: true`.
* Guarded `OcrService.dispose()` against in-flight ML Kit calls and wrapped `PdfPage.close()` / `PdfDocument.close()` in `try/catch`.
* Added `onFailed` and `emitEmptyResults` to `OcrQueueService` with `try/catch` protection so failed/empty jobs do not silently stall or vanish.
* Fixed `OcrMetadataExtractor` substring false positives (e.g. `lic` in `electricity`), excluded `Phone/Page/Fax No:` from ID matching, added Unicode title support, and switched ID matching to `allMatches`.

## 0.1.2

* Documented exact package limits and constraints (supported platforms, file formats, bounded PDF render dimensions, metadata extraction bounds, and isolate requirements) in `README.md`.

## 0.1.1

* Added package banner image (`assets/banner.png`) and expanded documentation covering Images, Multi-Page PDFs, and Scanned Documents (IDs, policies, invoices, utility bills, certificates, tax returns, statements, agreements, and medical reports).

## 0.1.0

* Initial release of `smart_doc_ocr`.
* On-device image OCR (`jpg`, `jpeg`, `png`, `webp`, `bmp`, `heic`, `heif`) via Google ML Kit (`TextRecognitionScript` configurable).
* Bounded-memory multi-page PDF OCR via `pdfx` with sequential page rendering, automatic temp-file cleanup, cancellation support, and `(currentPage, totalPages)` progress callbacks.
* Pure-Dart heuristic `OcrMetadataExtractor` inferring `suggestedTitle`, `documentId` (Policy, Invoice, PAN, GSTIN, Aadhaar, etc.), `docType`, `category`, and `issuer`.
* Extensible `DocTypeRule` and `CategoryRule` support for domain-specific classification and custom ID regexes.
* Sequential FIFO `OcrQueueService` with `ValueNotifier<OcrQueueStatus>` for non-blocking background batch indexing.
* `SmartDocOcr.scan(...)` one-liner returning `OcrResult` (text, page count, duration, and extracted metadata).
