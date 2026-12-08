/// Structured metadata inferred from raw OCR text and an optional filename.
class OcrExtractedMetadata {
  /// Suggested human-readable document title.
  final String? suggestedTitle;

  /// Extracted document identifier (e.g. Policy #, Invoice #, PAN, GSTIN, Aadhaar).
  final String? documentId;

  /// Classified document type (e.g. `Policy`, `Invoice`, `ID Card`).
  final String? docType;

  /// Classified high-level category (e.g. `Insurance`, `Tax`, `Home`).
  final String? category;

  /// Extracted issuing organization or institution name.
  final String? issuer;

  /// Creates an [OcrExtractedMetadata] instance.
  const OcrExtractedMetadata({
    this.suggestedTitle,
    this.documentId,
    this.docType,
    this.category,
    this.issuer,
  });

  /// Returns `true` if at least one metadata field is non-empty.
  bool get hasAny =>
      (suggestedTitle != null && suggestedTitle!.isNotEmpty) ||
      (documentId != null && documentId!.isNotEmpty) ||
      (docType != null && docType!.isNotEmpty) ||
      (category != null && category!.isNotEmpty) ||
      (issuer != null && issuer!.isNotEmpty);

  /// Returns a copy with the provided fields replaced.
  OcrExtractedMetadata copyWith({
    String? suggestedTitle,
    String? documentId,
    String? docType,
    String? category,
    String? issuer,
  }) {
    return OcrExtractedMetadata(
      suggestedTitle: suggestedTitle ?? this.suggestedTitle,
      documentId: documentId ?? this.documentId,
      docType: docType ?? this.docType,
      category: category ?? this.category,
      issuer: issuer ?? this.issuer,
    );
  }

  /// Converts this metadata into a JSON-serializable map.
  Map<String, String?> toMap() => {
        'suggestedTitle': suggestedTitle,
        'documentId': documentId,
        'docType': docType,
        'category': category,
        'issuer': issuer,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OcrExtractedMetadata &&
        other.suggestedTitle == suggestedTitle &&
        other.documentId == documentId &&
        other.docType == docType &&
        other.category == category &&
        other.issuer == issuer;
  }

  @override
  int get hashCode =>
      Object.hash(suggestedTitle, documentId, docType, category, issuer);

  @override
  String toString() => 'OcrExtractedMetadata('
      'suggestedTitle: $suggestedTitle, '
      'documentId: $documentId, '
      'docType: $docType, '
      'category: $category, '
      'issuer: $issuer)';
}

/// Custom rule for classifying documents into a [docType] (and optional [category])
/// based on keyword matches and optional ID patterns.
class DocTypeRule {
  /// Target document type label (e.g. `'Medical Claim'`).
  final String docType;

  /// Optional category label to associate when this rule wins (e.g. `'Healthcare'`).
  final String? category;

  /// Case-insensitive keywords scored against the extracted OCR text.
  final List<String> keywords;

  /// Optional regular expressions (with capture group 1) for extracting IDs
  /// specific to this document type.
  final List<RegExp> idPatterns;

  /// Creates a [DocTypeRule].
  const DocTypeRule({
    required this.docType,
    this.category,
    required this.keywords,
    this.idPatterns = const [],
  });
}

/// Custom rule for classifying documents into a [category] based on keywords.
class CategoryRule {
  /// Target category label (e.g. `'Healthcare'`).
  final String category;

  /// Case-insensitive keywords scored against the extracted OCR text.
  final List<String> keywords;

  /// Creates a [CategoryRule].
  const CategoryRule({
    required this.category,
    required this.keywords,
  });
}
