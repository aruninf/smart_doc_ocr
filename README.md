# smart_doc_ocr

[![pub package](https://img.shields.io/pub/v/smart_doc_ocr.svg)](https://pub.dev/packages/smart_doc_ocr)
[![pub points](https://img.shields.io/pub/points/smart_doc_ocr)](https://pub.dev/packages/smart_doc_ocr/score)
[![CI](https://github.com/aruninf/smart_doc_ocr/actions/workflows/ci.yml/badge.svg)](https://github.com/aruninf/smart_doc_ocr/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://opensource.org/licenses/MIT)

![smart_doc_ocr banner](https://raw.githubusercontent.com/aruninf/smart_doc_ocr/main/assets/banner.png)

A **100% free, offline, on-device Flutter OCR and Smart Document Metadata Extraction** package for mobile apps. Works seamlessly with **Images** (camera/gallery photos), **Multi-Page PDFs**, and **Scanned Documents** (ID cards, insurance policies, invoices, receipts, utility bills, tax returns, certificates, bank statements, rent agreements, medical reports, and more) using **Google ML Kit** and **pdfx** — extracting full text with bounded memory usage and automatically inferring structured metadata (**Title**, **Document ID / Policy # / PAN / GSTIN / Aadhaar**, **Document Type**, **Category**, and **Issuer**) before uploading.

---

## Features

| Capability | Input Formats | Output |
| --- | --- | --- |
| **On-Device Image OCR** | `.jpg`, `.jpeg`, `.png`, `.webp`, `.bmp`, `.heic`, `.heif` | Full extracted text via Google ML Kit (extensible `TextRecognitionScript`) |
| **Bounded Multi-Page PDF OCR** | `.pdf` | Page-by-page OCR text, `(currentPage, totalPages)` progress, cancellation, and page-1 PNG thumbnail |
| **Smart Metadata Extraction** | Raw OCR text + optional filename | `suggestedTitle`, `documentId`, `docType`, `category`, `issuer` |
| **Extensible Custom Rules** | `DocTypeRule`, `CategoryRule`, `RegExp` | Domain-specific document classification and ID matching |
| **Background OCR Queue** | Batch / synced files | Sequential FIFO `OcrQueueService` with live `ValueNotifier<OcrQueueStatus>` |

---

## How the Pipeline Works

```text
  [Camera / Gallery / File Picker (Image or PDF)]
                        │
                        ▼
        [Bounded Rendering (OcrService)]
   • Images: direct InputImage.fromFilePath
   • PDFs:   pdfx renders 1 page at a time (max 1600px) -> temp PNG -> ML Kit -> immediate cleanup
                        │
                        ▼
    [Metadata Inference (OcrMetadataExtractor)]
   • Title / Document Name
   • Document ID (Policy #, Invoice #, PAN, GSTIN, Aadhaar, Consumer/Ref #)
   • Document Type (Policy, ID Card, Utility Bill, Tax Return, Certificate, Invoice, etc.)
   • Category (Insurance, Tax, Home, Vehicles, Family)
   • Issuer / Organization
```

---

## Installation

Add `smart_doc_ocr` to your `pubspec.yaml`:

```yaml
dependencies:
  smart_doc_ocr: ^0.2.0
```

Then run:

```bash
flutter pub get
```

---

## Platform Setup (Important!)

### iOS (Swift Package Manager & CocoaPods)

- **Deployment Target**: Set iOS **15.0+** in your `Podfile` / Xcode project.
- **Swift Package Manager (Flutter 3.24+)**: When `google_mlkit_text_recognition` is linked via SPM:
  1. **Resource Bundle**: Copy `LatinOCRResources.bundle` into `ios/Runner/LatinOCRResources.bundle` and add it to the `Runner` target's **Copy Bundle Resources** build phase. Missing this causes `MLKTextRecognizer initWithLogger:options:` to throw an `NSException` at runtime.
  2. **Linker Flag**: Add `-ObjC` to `OTHER_LDFLAGS` in `Runner` build settings (`Debug`, `Release`, `Profile`). Missing this causes `doesNotRecognizeSelector:` crashes in ML Kit's static Objective-C categories.

### Android

- Set `minSdk` to **21** or higher in `android/app/build.gradle` / `android/app/build.gradle.kts` (required by `google_mlkit_text_recognition` and `pdfx`).

---

## Quick Start

### 1. One-Liner Scan (Text + Metadata)

```dart
import 'dart:io';
import 'package:smart_doc_ocr/smart_doc_ocr.dart';

final result = await SmartDocOcr.scan(
  File('/path/to/policy.pdf'),
  includeThumbnail: true,
  onProgress: (page, total) {
    debugPrint('Scanning page $page of $total');
  },
);

print(result.text);
print(result.metadata.suggestedTitle);
print(result.metadata.documentId);
print(result.metadata.docType);
print(result.metadata.category);
print(result.metadata.issuer);
```

### 2. Custom Document Rules & ID Patterns

```dart
final result = await SmartDocOcr.scan(
  file,
  customRules: [
    DocTypeRule(
      docType: 'Medical Claim',
      category: 'Healthcare',
      keywords: ['claim form', 'hospitalization', 'discharge summary'],
      idPatterns: [RegExp(r'Claim\s*#?\s*:\s*([A-Z0-9\-]+)')],
    ),
  ],
  customIssuers: ['Apollo Hospital'],
);
```

### 3. Background Batch Queue (`OcrQueueService`)

```dart
final queue = OcrQueueService<String>(
  onCompleted: (result) async {
    // Save result.text and result.metadata for result.payload (e.g. document ID)
  },
);

queue.enqueue(
  OcrQueueItem(
    payload: 'doc_123',
    title: 'Car Insurance Policy',
    file: file,
  ),
);

// Listen to queue.status (ValueNotifier<OcrQueueStatus>) in your UI
```

### 4. Pure-Dart Metadata Extraction Only

If you already have OCR text from another source, call `OcrMetadataExtractor.extract` directly without native dependencies:

```dart
final metadata = OcrMetadataExtractor.extract(
  rawOcrText,
  fallbackFileName: 'electricity_bill_oct.pdf',
);
```

---

## Limits & Constraints

| Area | Limit / Behavior | Notes |
| --- | --- | --- |
| **Supported Platforms** | **Android** (`minSdk >= 21`), **iOS** (`15.0+`) | Web and desktop are not supported by `google_mlkit_text_recognition`. |
| **Supported Formats** | `.jpg`, `.jpeg`, `.png`, `.webp`, `.bmp`, `.heic`, `.heif`, `.pdf` | Other formats (`.docx`, `.txt`, etc.) return an empty string and are skipped by `OcrQueueService`. |
| **PDF Render Resolution** | Default max `2048 px` (`1000 px` for page-1 thumbnail) | Configurable via `maxRenderDimension`; upscales small PDFs (`>= 1200 px`) and caps large ones to prevent native OOM. |
| **PDF Page Count** | **No hard page limit** | Pages render sequentially one-by-one with immediate temp PNG cleanup; cancellable via `isCancelled`. |
| **Title Inference** | Inspects first `5` non-empty lines (`4–60` chars) | Falls back to `Issuer + DocType`, `DocType`, or cleaned filename. |
| **Document ID Matching** | `4–25` alphanumeric chars (must include a digit) | Supports labeled IDs (Policy, Invoice, Claim, etc.), Indian PAN, GSTIN, and grouped 12-digit Aadhaar. |
| **Issuer Label Length** | `2–50` chars after `Issuer:` / `Issued by:` | Also matches built-in and `customIssuers` lists. |
| **Execution Isolate** | **Root Dart isolate only** | ML Kit and `pdfx` platform channels cannot run inside spawned background isolates. |
| **OCR Script** | Defaults to `TextRecognitionScript.latin` | Configurable via `script:` (non-Latin scripts require their corresponding iOS ML Kit resource bundle). |

---

## Contributing

Contributions, issues, and feature requests are welcome!
1. Fork [aruninf/smart_doc_ocr](https://github.com/aruninf/smart_doc_ocr) and create a feature branch (`feat/my-improvement`).
2. Keep platform-channel OCR calls on the root Dart isolate and dispose native handles (`PdfDocument`, `PdfPage`, `TextRecognizer`, temp files) in `finally`.
3. Add unit tests under `test/` and run:
   ```bash
   dart format --output=none --set-exit-if-changed .
   flutter analyze
   flutter test
   ```
4. Open a Pull Request!

---
**Author & Keywords:** Arun Kumar (`aruninf`) · `arunandroid` · `androidarun` · `arun android` · `arundidauli` · `android arun` · `arun kumar`
