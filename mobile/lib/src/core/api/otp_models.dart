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

/// One account a lookup found: a "Which account?" card (display name,
/// @username and role) and the ways to send it a code.
class OtpAccount {
  const OtpAccount({
    required this.accountRef,
    required this.label,
    required this.maskedEmail,
    required this.maskedPhone,
    required this.options,
    this.role = '',
    this.displayName = '',
    this.username = '',
  });

  final String accountRef;

  /// "Household", "Worker", ...
  final String label;

  /// "household" or "worker".
  final String role;
  final String displayName;
  final String username;
  final String maskedEmail;
  final String maskedPhone;
  final List<OtpOption> options;

  /// What tells two accounts apart when the card has no name to show.
  String get hint => maskedEmail.isNotEmpty ? maskedEmail : maskedPhone;

  factory OtpAccount.fromJson(Map<String, dynamic> json) {
    final username = json['username']?.toString() ?? '';
    final displayName = json['display_name']?.toString() ?? '';
    return OtpAccount(
      accountRef: json['account_ref']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      role: json['role']?.toString() ?? '',
      displayName: displayName.isNotEmpty ? displayName : username,
      username: username,
      maskedEmail: json['masked_email']?.toString() ?? '',
      maskedPhone: json['masked_phone']?.toString() ?? '',
      options: OtpOption.listFrom(json['options']),
    );
  }

  static List<OtpAccount> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) OtpAccount.fromJson(item),
    ];
  }
}

/// What a forgot-password lookup answers. Nothing was sent. With no match
/// the backend answers 200 with an empty [accounts] and a neutral [detail]
/// (a notice, not an error). That is only wording: a match lists its accounts,
/// so it does not hide whether an account exists.
class OtpLookup {
  const OtpLookup({
    required this.accounts,
    required this.heading,
    required this.detail,
  });

  final List<OtpAccount> accounts;

  /// "2 accounts use jo***@gmail.com. Pick the one you want to reset."
  final String heading;
  final String detail;

  factory OtpLookup.fromJson(Map<String, dynamic> json) => OtpLookup(
    accounts: OtpAccount.listFrom(json['accounts']),
    heading: json['heading']?.toString() ?? '',
    detail: json['detail']?.toString() ?? '',
  );
}

/// The sign-up code lookup: one account (with its reference), or several when
/// a Worker and a Household account on one email are both waiting.
class SignupLookup {
  const SignupLookup({
    required this.accountRef,
    required this.options,
    required this.accounts,
  });

  final String accountRef;
  final List<OtpOption> options;
  final List<OtpAccount> accounts;
}

/// A verified reset code: the token only it can set a password with, and the
/// account it is for.
class OtpVerified {
  const OtpVerified({
    required this.resetToken,
    required this.username,
    required this.roleLabel,
  });

  final String resetToken;
  final String username;
  final String roleLabel;
}

/// A finished reset: which account changed and, when another account shares
/// the email or number, that it was left alone.
class OtpResetDone {
  const OtpResetDone({
    required this.username,
    required this.roleLabel,
    required this.note,
  });

  final String username;
  final String roleLabel;
  final String note;
}

/// Which roles an email already has accounts for, from the sign-up form's
/// email check.
class EmailRoleStatus {
  const EmailRoleStatus({
    required this.email,
    required this.taken,
    required this.available,
    required this.message,
  });

  final String email;
  final List<String> taken;
  final List<String> available;
  final String message;

  bool blocks(String role) => !available.contains(role);
}

/// One choice when an email's Worker and Household accounts share a password.
class LoginChoice {
  const LoginChoice({
    required this.role,
    required this.roleLabel,
    required this.username,
  });

  final String role;
  final String roleLabel;
  final String username;

  static List<LoginChoice> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>)
          LoginChoice(
            role: item['role']?.toString() ?? '',
            roleLabel: item['role_label']?.toString() ?? '',
            username: item['username']?.toString() ?? '',
          ),
    ];
  }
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
    resendIn: (json['resend_in'] as num?)?.toInt() ?? 30,
    expiresIn: (json['expires_in'] as num?)?.toInt() ?? 0,
    options: OtpOption.listFrom(json['options']),
  );
}
