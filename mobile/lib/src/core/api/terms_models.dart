/// One heading of the Terms & Agreements, with its paragraphs and bullets.
class TermsSection {
  const TermsSection({
    required this.heading,
    this.paragraphs = const [],
    this.bullets = const [],
  });

  final String heading;
  final List<String> paragraphs;
  final List<String> bullets;

  factory TermsSection.fromJson(Map<String, dynamic> json) => TermsSection(
    heading: json['heading']?.toString() ?? '',
    paragraphs: _strings(json['paragraphs']),
    bullets: _strings(json['bullets']),
  );
}

/// The Terms & Agreements the backend serves (`GET /accounts/terms/`), the
/// same copy the website shows.
class TermsDocument {
  const TermsDocument({
    required this.version,
    required this.title,
    required this.agreementLabel,
    required this.sections,
  });

  final String version;
  final String title;

  /// The words beside the tick box.
  final String agreementLabel;
  final List<TermsSection> sections;

  factory TermsDocument.fromJson(Map<String, dynamic> json) => TermsDocument(
    version: json['version']?.toString() ?? '',
    title: (json['title']?.toString() ?? '').isEmpty
        ? 'Terms & Agreements'
        : json['title'].toString(),
    agreementLabel: (json['agreement_label']?.toString() ?? '').isEmpty
        ? 'I have read and agree to the Terms and Agreements'
        : json['agreement_label'].toString(),
    sections: [
      for (final section in (json['sections'] as List<dynamic>? ?? const []))
        if (section is Map<String, dynamic>) TermsSection.fromJson(section),
    ],
  );
}

/// What the sign-up code check says. A backend with the terms step holds the
/// account until the terms are accepted and hands back a [termsToken]; an
/// older one has already confirmed the account ([termsRequired] is false).
class SignupCodeResult {
  const SignupCodeResult({
    this.termsRequired = false,
    this.termsToken = '',
    this.termsVersion = '',
  });

  final bool termsRequired;
  final String termsToken;
  final String termsVersion;

  factory SignupCodeResult.fromJson(Map<String, dynamic> json) =>
      SignupCodeResult(
        termsRequired: json['terms_required'] == true,
        termsToken: json['terms_token']?.toString() ?? '',
        termsVersion: json['terms_version']?.toString() ?? '',
      );
}

List<String> _strings(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item != null) item.toString(),
];
