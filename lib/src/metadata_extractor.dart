import 'models/doc_metadata.dart';

/// Pure-Dart heuristic extractor that infers document title, ID/number,
/// document type, category, and issuer from raw OCR text.
class OcrMetadataExtractor {
  const OcrMetadataExtractor._();

  static const List<DocTypeRule> _defaultDocTypeRules = [
    DocTypeRule(
      docType: 'Policy',
      keywords: [
        'insurance policy',
        'policy schedule',
        'policy number',
        'sum assured',
        'policyholder',
        'premium',
        'coverage',
        'insurer',
      ],
    ),
    DocTypeRule(
      docType: 'ID Card',
      keywords: [
        'permanent account number',
        'pan card',
        'aadhaar',
        'uidai',
        'passport',
        'driving licence',
        'driving license',
        'voter id',
        'identity card',
        'government of india',
      ],
    ),
    DocTypeRule(
      docType: 'Tax Return',
      keywords: [
        'income tax',
        'form 16',
        'form 26as',
        'assessment year',
        'itr',
        'taxable income',
        'tds',
        'w-2',
        '1040',
      ],
    ),
    DocTypeRule(
      docType: 'Certificate',
      keywords: [
        'birth certificate',
        'marriage certificate',
        'certificate of',
        'hereby certify',
        'municipal corp',
        'registrar of births',
      ],
    ),
    DocTypeRule(
      docType: 'Utility Bill',
      keywords: [
        'electricity bill',
        'water bill',
        'gas bill',
        'consumer no',
        'meter no',
        'kwh',
        'billing period',
        'due date',
      ],
    ),
    DocTypeRule(
      docType: 'Agreement',
      keywords: [
        'rent agreement',
        'lease agreement',
        'tenancy',
        'landlord',
        'lessee',
        'lessor',
        'hereby agreed',
      ],
    ),
    DocTypeRule(
      docType: 'Invoice',
      keywords: [
        'tax invoice',
        'invoice no',
        'invoice #',
        'gstin',
        'subtotal',
        'bill to',
      ],
    ),
    DocTypeRule(
      docType: 'Receipt',
      keywords: [
        'receipt',
        'payment received',
        'paid amount',
        'transaction id',
      ],
    ),
    DocTypeRule(
      docType: 'Statement',
      keywords: [
        'bank statement',
        'account statement',
        'opening balance',
        'closing balance',
        'ifsc',
      ],
    ),
    DocTypeRule(
      docType: 'Medical Report',
      keywords: [
        'patient name',
        'diagnosis',
        'prescription',
        'hospital',
        'lab report',
        'pathology',
      ],
    ),
  ];

  static const List<CategoryRule> _defaultCategoryRules = [
    CategoryRule(
      category: 'Vehicles',
      keywords: [
        'car insurance',
        'motor insurance',
        'vehicle',
        'registration certificate',
        'chassis',
        'engine no',
        'driving licence',
        'driving license',
        'rto',
      ],
    ),
    CategoryRule(
      category: 'Insurance',
      keywords: [
        'insurance',
        'policy',
        'premium',
        'claim',
        'sum assured',
        'bajaj allianz',
        'hdfc ergo',
        'icici lombard',
        'lic',
      ],
    ),
    CategoryRule(
      category: 'Tax',
      keywords: [
        'income tax',
        'itr',
        'form 16',
        'form 26as',
        'assessment year',
        'tds',
        'gstin',
        'tax invoice',
        'pan card',
        'permanent account number',
      ],
    ),
    CategoryRule(
      category: 'Home',
      keywords: [
        'electricity',
        'water bill',
        'gas bill',
        'rent agreement',
        'lease agreement',
        'property tax',
        'broadband',
        'maintenance',
        'landlord',
      ],
    ),
    CategoryRule(
      category: 'Family',
      keywords: [
        'birth certificate',
        'marriage certificate',
        'passport',
        'aadhaar',
        'school',
        'patient',
        'hospital',
        'prescription',
      ],
    ),
  ];

  static final List<RegExp> _defaultIdPatterns = [
    RegExp(
      r'(?:Policy|Claim|Certificate|Invoice|Bill|Account|Reference|Ref|Receipt|Order|Application|Consumer|Registration|Licence|License|Passport|Document|Doc)\s*(?:No\.?|Number|#|ID)\s*[:\-]?\s*([A-Z0-9][A-Z0-9\-\/]{3,24})',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:ID|No\.?)\s*[:\-]\s*([A-Z0-9][A-Z0-9\-\/]{4,24})',
      caseSensitive: false,
    ),
    // Indian PAN
    RegExp(r'\b([A-Z]{5}[0-9]{4}[A-Z])\b'),
    // GSTIN
    RegExp(r'\b(\d{2}[A-Z]{5}\d{4}[A-Z][A-Z\d]Z[A-Z\d])\b'),
    // Aadhaar 12-digit grouped
    RegExp(r'\b(\d{4}\s\d{4}\s\d{4})\b'),
  ];

  static const List<String> _defaultKnownIssuers = [
    'Bajaj Allianz',
    'HDFC Ergo',
    'ICICI Lombard',
    'LIC',
    'State Bank of India',
    'HDFC Bank',
    'ICICI Bank',
    'Income Tax Department',
    'UIDAI',
    'Municipal Corp',
  ];

  /// Extracts structured metadata from [ocrText].
  ///
  /// Optional [fallbackFileName] is used to derive a clean title when no
  /// suitable header line or issuer/docType combination is found.
  ///
  /// Supply [customDocTypeRules], [customCategoryRules], [customIdPatterns],
  /// or [customIssuers] to extend or override matching for domain-specific
  /// documents. Custom rules are evaluated alongside defaults, with custom ID
  /// patterns checked first.
  static OcrExtractedMetadata extract(
    String ocrText, {
    String? fallbackFileName,
    List<DocTypeRule> customDocTypeRules = const [],
    List<CategoryRule> customCategoryRules = const [],
    List<RegExp> customIdPatterns = const [],
    List<String> customIssuers = const [],
  }) {
    final trimmed = ocrText.trim();
    if (trimmed.isEmpty) {
      return OcrExtractedMetadata(
        suggestedTitle: _cleanFileName(fallbackFileName),
      );
    }

    final lower = trimmed.toLowerCase();

    final allDocTypeRules = [...customDocTypeRules, ..._defaultDocTypeRules];
    final winningDocRule = _matchBestDocTypeRule(allDocTypeRules, lower);
    final docType = winningDocRule?.docType;

    final allCategoryRules = [...customCategoryRules, ..._defaultCategoryRules];
    final category = _matchBestCategoryRule(allCategoryRules, lower) ??
        winningDocRule?.category;

    final combinedIdPatterns = <RegExp>[
      ...customIdPatterns,
      if (winningDocRule != null) ...winningDocRule.idPatterns,
      ..._defaultIdPatterns,
    ];
    final documentId = _extractId(trimmed, combinedIdPatterns);

    final issuer = _extractIssuer(
      trimmed,
      knownIssuers: [...customIssuers, ..._defaultKnownIssuers],
    );

    final suggestedTitle = _extractTitle(
      trimmed,
      docType: docType,
      issuer: issuer,
      fallbackFileName: fallbackFileName,
    );

    return OcrExtractedMetadata(
      suggestedTitle: suggestedTitle,
      documentId: documentId,
      docType: docType,
      category: category,
      issuer: issuer,
    );
  }

  static DocTypeRule? _matchBestDocTypeRule(
    List<DocTypeRule> rules,
    String lowerText,
  ) {
    DocTypeRule? bestRule;
    var bestScore = 0;

    for (final rule in rules) {
      var score = 0;
      for (final kw in rule.keywords) {
        if (lowerText.contains(kw.toLowerCase())) {
          score++;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        bestRule = rule;
      }
    }
    return bestRule;
  }

  static String? _matchBestCategoryRule(
    List<CategoryRule> rules,
    String lowerText,
  ) {
    String? bestLabel;
    var bestScore = 0;

    for (final rule in rules) {
      var score = 0;
      for (final kw in rule.keywords) {
        if (lowerText.contains(kw.toLowerCase())) {
          score++;
        }
      }
      if (score > bestScore) {
        bestScore = score;
        bestLabel = rule.category;
      }
    }
    return bestLabel;
  }

  static String? _extractId(String text, List<RegExp> patterns) {
    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);
      if (match != null && match.groupCount >= 1) {
        final candidate = match.group(1)?.trim();
        if (candidate != null &&
            candidate.length >= 4 &&
            RegExp(r'\d').hasMatch(candidate)) {
          return candidate;
        }
      }
    }
    return null;
  }

  static String? _extractIssuer(
    String text, {
    required List<String> knownIssuers,
  }) {
    final labeled = RegExp(
      r'(?:Issued\s+by|Issuer|From|Company|Provider|Bank|Insurer)\s*[:\-]\s*([^\n\r]{2,50})',
      caseSensitive: false,
    ).firstMatch(text);
    if (labeled != null) {
      final value = labeled.group(1)?.trim();
      if (value != null && value.length >= 2) return value;
    }

    final lower = text.toLowerCase();
    for (final issuer in knownIssuers) {
      if (lower.contains(issuer.toLowerCase())) {
        return issuer;
      }
    }
    return null;
  }

  static String? _extractTitle(
    String text, {
    String? docType,
    String? issuer,
    String? fallbackFileName,
  }) {
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('--- Page '))
        .toList();

    for (final line in lines.take(5)) {
      if (line.length >= 4 &&
          line.length <= 60 &&
          RegExp(r'[a-zA-Z]{3,}').hasMatch(line) &&
          !RegExp(r'^\d[\d\s/\-:.,]*$').hasMatch(line) &&
          !line.contains('@')) {
        return line;
      }
    }

    if (issuer != null && docType != null) {
      return '$issuer $docType';
    }
    if (docType != null) {
      return docType;
    }
    return _cleanFileName(fallbackFileName);
  }

  static String? _cleanFileName(String? fileName) {
    if (fileName == null || fileName.trim().isEmpty) return null;
    final cleaned = fileName
        .replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '')
        .replaceAll(RegExp(r'[_\-]+'), ' ')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }
}
