import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';
import '../../features/worker/data/worker_models.dart' show VerificationRequest;
import '../constants/gawago_options.dart';
import '../utils/display_formatters.dart';
import 'async_state.dart';
import 'authenticated_image.dart';
import 'authenticated_shell.dart';
import 'web_form_controls.dart';

/// Sends the documents; returns the reason when the backend rejected them on
/// arrival (a blocked ID number), or null once they wait for review.
typedef VerificationSubmitter =
    Future<String?> Function({
      required String primaryPath,
      required String secondaryPath,
      required String primaryIdType,
      required String primaryIdNumber,
      String primaryIdOtherName,
      String notes,
    });

/// Get Verified, as the website shows it at phone width for both roles
/// (AppViews.jsx "worker-get-verified" / "household-get-verified"):
/// "You're verified" with the sent documents, "Verification Under Review"
/// while an admin looks, or the form to send documents (with the reason if
/// the last ones were rejected). Only [whyGetVerified] and where Cancel goes
/// differ between a worker and a household.
class GetVerifiedView extends StatefulWidget {
  const GetVerifiedView({
    super.key,
    required this.loadAccountStatus,
    required this.loadRequests,
    required this.submit,
    required this.whyGetVerified,
    required this.onSubmitted,
    required this.onCancel,
  });

  /// The account's own verification_status ("verified", "pending", ...).
  final Future<String> Function() loadAccountStatus;
  final Future<List<VerificationRequest>> Function() loadRequests;
  final VerificationSubmitter submit;

  /// The sentence after "Why get verified?".
  final String whyGetVerified;
  final VoidCallback onSubmitted;

  /// The form's Cancel: back to the Dashboard, as on the web.
  final VoidCallback onCancel;

  @override
  State<GetVerifiedView> createState() => _GetVerifiedViewState();
}

typedef _VerificationData = (String, List<VerificationRequest>);

class _GetVerifiedViewState extends State<GetVerifiedView> {
  String? _primary;
  String? _secondary;
  String? _idType;
  final _idOtherName = TextEditingController();
  final _idNumber = TextEditingController();
  final _notes = TextEditingController();
  bool _submitting = false;
  late Future<_VerificationData> _future = _load();

  Future<_VerificationData> _load() async {
    final values = await Future.wait<Object>([
      widget.loadAccountStatus(),
      widget.loadRequests(),
    ]);
    return (values[0] as String, values[1] as List<VerificationRequest>);
  }

  @override
  void dispose() {
    _idOtherName.dispose();
    _idNumber.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<String?> _pick() async {
    const group = XTypeGroup(
      label: 'Verification documents',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif', 'pdf'],
    );
    return (await openFile(acceptedTypeGroups: [group]))?.path;
  }

  void _say(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_idType == null) {
      _say('Choose which government ID you are uploading.');
      return;
    }
    if (_idType == 'other' && _idOtherName.text.trim().isEmpty) {
      _say('Name the government ID you are uploading.');
      return;
    }
    // Same bounds as the backend: 4 to 30 letters and digits once dashes
    // and spaces are dropped.
    final idNumberLength = _idNumber.text
        .replaceAll(RegExp(r'[^0-9A-Za-z]'), '')
        .length;
    if (idNumberLength < 4 || idNumberLength > 30) {
      _say('Enter the ID number exactly as it is printed on your ID.');
      return;
    }
    if (_primary == null || _secondary == null) {
      _say('Choose both required documents.');
      return;
    }
    setState(() => _submitting = true);
    try {
      final rejectedNote = await widget.submit(
        primaryPath: _primary!,
        secondaryPath: _secondary!,
        primaryIdType: _idType!,
        primaryIdNumber: _idNumber.text.trim(),
        primaryIdOtherName: _idOtherName.text.trim(),
        notes: _notes.text.trim(),
      );
      widget.onSubmitted();
      if (!mounted) return;
      setState(() {
        _future = _load();
      });
      _say(rejectedNote ?? 'Verification submitted for review.');
    } catch (error) {
      if (mounted) _say(friendlyApiError(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_VerificationData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppErrorState(
            error: snapshot.error,
            // A block body: setState must not be handed the Future.
            onRetry: () => setState(() {
              _future = _load();
            }),
          );
        }
        if (!snapshot.hasData) return const AppLoadingState();
        final (accountStatus, requests) = snapshot.data!;
        final latest = requests.isEmpty ? null : requests.first;
        final latestStatus = latest?.status.trim().toLowerCase() ?? '';
        // The account's own status decides, as on the web: an account
        // verified with no request on file was shown the upload form.
        final verified =
            accountStatus.trim().toLowerCase() == 'verified' ||
            latestStatus == 'approved' ||
            latestStatus == 'verified';
        final pending = !verified && latestStatus == 'pending';
        // The web's text has no letter spacing unless a style says so; the
        // theme's 0.25 px made lines wrap a word early.
        return DefaultTextStyle.merge(
          style: const TextStyle(letterSpacing: 0),
          child: ListView(
            // The web's 12 px page padding, then 20 px above the verified
            // and under-review cards and 24 px above the form (measured at
            // 390 px).
            padding: EdgeInsets.fromLTRB(
              12,
              verified || pending ? 32 : 36,
              12,
              96,
            ),
            children: [
              if (verified)
                _approvedCard(latest)
              else if (pending)
                _pendingCard(latest!)
              else
                _formCard(latestStatus == 'rejected' ? latest : null),
            ],
          ),
        );
      },
    );
  }

  Widget _approvedCard(VerificationRequest? latest) {
    final approvedOn = latest?.approvedOnSentence.trim() ?? '';
    // "Approved on Oct 20, 2026." -> "Oct 20, 2026"
    final approvedDate = approvedOn.isEmpty
        ? ''
        : approvedOn.replaceFirst('Approved on ', '').replaceAll('.', '');
    final note = latest?.reviewNote.trim() ?? '';
    return _VerificationCard(
      title: 'Verification',
      child: Padding(
        padding: const EdgeInsets.all(25.6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VerificationBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _VerificationHeading("You're verified"),
                  const SizedBox(height: 5.6),
                  Text(
                    '${approvedOn.isEmpty ? '' : '$approvedOn '}'
                    "Your documents were approved. There's nothing else you "
                    'need to do.',
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Primary ID',
              value: latest?.primaryName.trim().isNotEmpty ?? false
                  ? latest!.primaryName
                  : 'Primary ID',
              buttonLabel: 'Primary ID',
              url: latest?.primaryUrl ?? '',
              fileType: latest?.primaryFileType ?? '',
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Supporting Document',
              value: latest?.secondaryName.trim().isNotEmpty ?? false
                  ? latest!.secondaryName
                  : 'Supporting document',
              buttonLabel: 'Supporting Document',
              url: latest?.secondaryUrl ?? '',
              fileType: latest?.secondaryFileType ?? '',
            ),
            const SizedBox(height: 20),
            _VerificationBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _VerificationLabel('Admin Note'),
                  const SizedBox(height: 4),
                  Text(
                    note.isNotEmpty
                        ? note
                        : (approvedDate.isEmpty
                              ? 'Approved by the admin team.'
                              : 'Approved by the admin team on '
                                    '$approvedDate.'),
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pendingCard(VerificationRequest latest) {
    final submitted = _longDateTime(latest.submittedAt);
    return _VerificationCard(
      title: 'Verification Under Review',
      child: Padding(
        padding: const EdgeInsets.all(25.6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VerificationBox(
              pending: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12.8,
                      vertical: 6.72,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFFF7DF), Color(0xFFFFE8A8)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: const Color(0xFFF6D36B)),
                      // The web's 0 10px 22px soft shadow.
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1F10224D),
                          blurRadius: 18.2,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: const Text(
                      'Under Review',
                      style: TextStyle(
                        fontSize: 12.48,
                        height: 1.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.25,
                        color: Color(0xFF8A5C00),
                      ),
                    ),
                  ),
                  const SizedBox(height: 13.6),
                  const _VerificationHeading(
                    'Your documents have been submitted',
                  ),
                  const SizedBox(height: 5.6),
                  const Text(
                    'The verification form is locked while an admin reviews '
                    'your documents. You will receive a notification after a '
                    'decision is made.',
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Primary ID',
              value: latest.primaryName.trim().isEmpty
                  ? 'Primary ID submitted'
                  : latest.primaryName,
            ),
            const SizedBox(height: 20),
            _VerificationDocumentBox(
              label: 'Supporting Document',
              value: latest.secondaryName.trim().isEmpty
                  ? 'Supporting document submitted'
                  : latest.secondaryName,
            ),
            const SizedBox(height: 20),
            _VerificationBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _VerificationLabel('Submission Status'),
                  const SizedBox(height: 4),
                  Text(
                    'Submitted ${submitted.isEmpty ? 'for admin review' : submitted}. '
                    'You can submit new documents only if this request is '
                    'rejected.',
                    style: _verificationValueStyle,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formCard(VerificationRequest? rejected) {
    final reason = rejected?.reviewNote.trim() ?? '';
    return _VerificationCard(
      title: 'Submit Verification Documents',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rejected != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3DF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFECD2A2)),
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(
                        text: 'Your last submission was rejected.',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text:
                            ' ${reason.isEmpty ? '' : 'Reason: “$reason” '}'
                            'Fix this and submit again; an admin will review '
                            'it.',
                      ),
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Color(0xFF7A5216),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            _VerificationBox(
              padding: 12,
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Why get verified?',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: ' ${widget.whyGetVerified}'),
                  ],
                ),
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: GawaGoColors.ink,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const _VerificationFormLabel(
              'Which government ID are you uploading?',
            ),
            const SizedBox(height: 8),
            WebSelectBox(
              value: _idType == null
                  ? null
                  : gawagoGovernmentIdTypes
                        .firstWhere((option) => option.value == _idType)
                        .label,
              hint: '---Select ID Type---',
              items: [
                for (final option in gawagoGovernmentIdTypes) option.label,
              ],
              onChanged: (label) => setState(
                () => _idType = gawagoGovernmentIdTypes
                    .firstWhere((option) => option.label == label)
                    .value,
              ),
            ),
            if (_idType == 'other') ...[
              const SizedBox(height: 8),
              const _VerificationFormLabel('Name the ID'),
              const SizedBox(height: 8),
              WebTextBox(
                controller: _idOtherName,
                hint: 'e.g. PRC Professional ID',
                maxLength: 255,
              ),
            ],
            const SizedBox(height: 16),
            const _VerificationFormLabel('ID number'),
            const SizedBox(height: 8),
            WebTextBox(
              key: const Key('verification-id-number'),
              controller: _idNumber,
              hint: 'e.g. N01-23-456789',
              maxLength: 64,
            ),
            const SizedBox(height: 4),
            const Text(
              'Type it exactly as printed on the ID. Only admins see it.',
              style: _verificationHelpStyle,
            ),
            const SizedBox(height: 16),
            const _VerificationFormLabel('Primary ID Document'),
            const SizedBox(height: 8),
            _VerificationFileBox(
              path: _primary,
              label: 'Primary ID Document',
              onPick: () async {
                final value = await _pick();
                if (value != null) setState(() => _primary = value);
              },
            ),
            const SizedBox(height: 4),
            const Text(
              'Upload a clear photo or scan of the ID you chose above.',
              style: _verificationHelpStyle,
            ),
            if (_primary != null) ...[
              const SizedBox(height: 4),
              Text(
                'Selected: ${_fileName(_primary!)}',
                style: _verificationHelpStyle,
              ),
            ],
            const SizedBox(height: 16),
            const _VerificationFormLabel('Supporting Document'),
            const SizedBox(height: 8),
            _VerificationFileBox(
              path: _secondary,
              label: 'Supporting Document',
              onPick: () async {
                final value = await _pick();
                if (value != null) setState(() => _secondary = value);
              },
            ),
            const SizedBox(height: 4),
            const Text(
              'Accepted: Barangay clearance, NBI clearance, certificate of '
              'employment, etc.',
              style: _verificationHelpStyle,
            ),
            if (_secondary != null) ...[
              const SizedBox(height: 4),
              Text(
                'Selected: ${_fileName(_secondary!)}',
                style: _verificationHelpStyle,
              ),
            ],
            const SizedBox(height: 16),
            const _VerificationFormLabel('Additional Notes (Optional)'),
            const SizedBox(height: 8),
            WebTextBox(
              controller: _notes,
              lines: 3,
              hint: 'Add any notes about your submitted documents...',
            ),
            const SizedBox(height: 16),
            // A row as on the web; under large text Cancel drops below
            // rather than running off the edge.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  style: webButtonStyle(
                    filled: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 38),
                    fontSize: 16,
                  ),
                  child: Text(
                    _submitting ? 'Submitting...' : 'Submit Documents',
                  ),
                ),
                OutlinedButton(
                  onPressed: _submitting ? null : widget.onCancel,
                  style: webButtonStyle(
                    filled: false,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 38),
                    fontSize: 16,
                  ),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _fileName(String path) => path.split(RegExp(r'[/\\]')).last;

/// "December 2, 2026 at 10:27 PM", as the web writes a submission time.
String _longDateTime(String value) =>
    formatLongDateTime(parseBackendDateTime(value.trim()));

const _verificationValueStyle = TextStyle(
  fontSize: 14.08,
  height: 1.5,
  color: GawaGoColors.inkMuted,
);

const _verificationHelpStyle = TextStyle(
  fontSize: 14,
  height: 1.5,
  color: GawaGoColors.inkMuted,
);

/// The web's .verification-card: a titled card over a rule.
class _VerificationCard extends StatelessWidget {
  const _VerificationCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: GawaGoColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: GawaGoColors.line),
        boxShadow: const [
          BoxShadow(
            color: GawaGoColors.line,
            blurRadius: 16.5,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14.4),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: GawaGoColors.line)),
            ),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.32,
                  color: GawaGoColors.ink,
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// A pale rounded box inside the card (banner, document, note); gold while
/// the request waits for review.
class _VerificationBox extends StatelessWidget {
  const _VerificationBox({
    required this.child,
    this.pending = false,
    this.padding = 20,
  });

  final Widget child;
  final bool pending;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: pending ? const Color(0x1FD6AA48) : const Color(0x80F1E7CC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: pending ? const Color(0x73C49234) : GawaGoColors.line,
        ),
      ),
      child: child,
    );
  }
}

class _VerificationHeading extends StatelessWidget {
  const _VerificationHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: gawagoHeading(
          fontSize: 18.4,
          height: 1.2,
          fontWeight: FontWeight.w800,
        ).copyWith(letterSpacing: -0.184),
      ),
    );
  }
}

class _VerificationLabel extends StatelessWidget {
  const _VerificationLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontFamily: GawaGoColors.fontHeading,
        fontSize: 14.4,
        height: 1.5,
        fontWeight: FontWeight.w800,
        color: GawaGoColors.ink,
      ),
    );
  }
}

class _VerificationFormLabel extends StatelessWidget {
  const _VerificationFormLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: webFormText(
        16,
        weight: FontWeight.w700,
        family: GawaGoColors.fontHeading,
      ),
    );
  }
}

/// One sent document: its name, and on the verified page a small
/// "View ..." link (dimmed when there is no file to open).
class _VerificationDocumentBox extends StatelessWidget {
  const _VerificationDocumentBox({
    required this.label,
    required this.value,
    this.buttonLabel,
    this.url = '',
    this.fileType = '',
  });

  final String label;
  final String value;
  final String? buttonLabel;
  final String url;
  final String fileType;

  void _open(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(label),
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        content: SizedBox(
          width: double.maxFinite,
          child: fileType == 'image'
              ? AuthenticatedImage(
                  url: url,
                  fit: BoxFit.contain,
                  unavailableLabel: 'Photo no longer available',
                )
              : CertificateFileNote(isPdf: fileType == 'pdf'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canOpen = url.isNotEmpty;
    return _VerificationBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _VerificationLabel(label),
          const SizedBox(height: 4),
          Text(value, style: _verificationValueStyle),
          if (buttonLabel != null) ...[
            const SizedBox(height: 12),
            Opacity(
              opacity: canOpen ? 1 : 0.75,
              child: InkWell(
                onTap: canOpen ? () => _open(context) : null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The web's small card outline before the link.
                    Container(
                      width: 13.6,
                      height: 10.4,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        border: const Border.fromBorderSide(
                          BorderSide(color: GawaGoColors.leafText, width: 2),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5.6),
                    Flexible(
                      child: Text(
                        canOpen ? 'View $buttonLabel' : buttonLabel!,
                        style: const TextStyle(
                          fontSize: 13.12,
                          height: 1.5,
                          fontWeight: FontWeight.w700,
                          color: GawaGoColors.leafText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The web's file input: "Choose File | No file chosen" in a 38 px box.
class _VerificationFileBox extends StatelessWidget {
  const _VerificationFileBox({
    required this.path,
    required this.label,
    required this.onPick,
  });

  final String? path;
  final String label;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final name = path == null ? 'No file chosen' : _fileName(path!);
    return Semantics(
      // Its own node, or the label merges into the panel around it.
      container: true,
      button: true,
      label: '$label, Choose File, $name',
      // excludeSemantics drops the InkWell's action too, so it is given here.
      onTap: onPick,
      excludeSemantics: true,
      child: Material(
        color: GawaGoColors.input,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: GawaGoColors.inputBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPick,
          child: SizedBox(
            height: 38,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: GawaGoColors.surface,
                    border: Border(
                      right: BorderSide(color: GawaGoColors.inputBorder),
                    ),
                  ),
                  child: Text('Choose File', style: webFormText(16)),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: webFormText(16),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
