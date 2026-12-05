/// One-time codes for confirming a new account and resetting a password.
///
/// The backend decides which ways an account can be sent a code and returns
/// only masked values ("jo***@gmail.com", "0999****1"), plus a signed
/// `account_ref` that carries the account through the rest of the flow. The
/// app never holds a whole email or number from these replies.
class OtpOption {
  const OtpOption({
    required this.channel,
    required this.label,
    required this.masked,
  });

  /// "email" or "sms".
  final String channel;

  /// "Email" or "Text message", worded by the backend.
  final String label;
  final String masked;

  bool get isEmail => channel == 'email';

  factory OtpOption.fromJson(Map<String, dynamic> json) => OtpOption(
    channel: json['channel']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    masked: json['masked']?.toString() ?? '',
  );

  static List<OtpOption> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) OtpOption.fromJson(item),
    ];
  }
}

/// One account a lookup found: a row in "Choose your account" and the ways to
/// send it a code.
class OtpAccount {
  const OtpAccount({
    required this.accountRef,
    required this.label,
    required this.maskedEmail,
    required this.maskedPhone,
    required this.options,
  });

  final String accountRef;

  /// "Household", "Worker", ...
  final String label;
  final String maskedEmail;
  final String maskedPhone;
  final List<OtpOption> options;

  /// What tells two accounts apart in the picker.
  String get hint => maskedEmail.isNotEmpty ? maskedEmail : maskedPhone;

  factory OtpAccount.fromJson(Map<String, dynamic> json) => OtpAccount(
    accountRef: json['account_ref']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    maskedEmail: json['masked_email']?.toString() ?? '',
    maskedPhone: json['masked_phone']?.toString() ?? '',
    options: OtpOption.listFrom(json['options']),
  );
}

/// What a send reply says: which channel it went by, where (masked), how long
/// before another code may be asked for, and how long this one lasts.
class OtpSent {
  const OtpSent({
    required this.channel,
    required this.sentTo,
    required this.resendIn,
    required this.expiresIn,
    required this.options,
  });

  final String channel;
  final String sentTo;
  final int resendIn;
  final int expiresIn;
  final List<OtpOption> options;

  bool get viaText => channel == 'sms';

  factory OtpSent.fromJson(Map<String, dynamic> json) => OtpSent(
    channel: json['channel']?.toString() ?? '',
    sentTo: json['sent_to']?.toString() ?? '',
    resendIn: (json['resend_in'] as num?)?.toInt() ?? 60,
    expiresIn: (json['expires_in'] as num?)?.toInt() ?? 0,
    options: OtpOption.listFrom(json['options']),
  );
}
