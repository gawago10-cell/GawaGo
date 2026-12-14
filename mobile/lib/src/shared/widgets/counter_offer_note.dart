import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';
import '../models/counter_offer.dart';
import '../utils/display_formatters.dart';

/// One paragraph describing a counter offer, with Accept / Decline for the
/// household while it is still open.
///
/// Styled like the website's `household-process-note`: a borderless tinted
/// box, green-tinted on the worker's own list ("You proposed") and beige in
/// the household's Applicants dialog, with small Accept offer / Decline
/// buttons (Bootstrap btn-sm: 31 px tall, 14 px bold).
class CounterOfferNote extends StatelessWidget {
  const CounterOfferNote({
    super.key,
    required this.offer,
    required this.rateTypeLabel,
    this.workerName = '',
    this.onAccept,
    this.onDecline,
  });

  final CounterOffer offer;
  final String rateTypeLabel;

  /// The worker who proposed it; empty reads "You proposed".
  final String workerName;
  final VoidCallback? onAccept;
  final VoidCallback? onDecline;

  static const _words = {
    'pending': 'Waiting for an answer',
    'accepted': 'Accepted',
    'declined': 'Declined',
  };

  // The website's colours: `.worker-dashboard .household-process-note`
  // (leaf tint, #4E5A3E) and `.household-process-note` (#F7F4EC, #565E4E).
  static const _workerText = Color(0xFF4E5A3E);
  static const _householdBackground = Color(0xFFF7F4EC);

  static final _buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );
  // A button's textStyle replaces the theme's, so the family is named here.
  static const _buttonText = TextStyle(
    fontFamily: GawaGoColors.fontBody,
    fontSize: 14,
    fontWeight: FontWeight.w700,
    height: 1.5,
    letterSpacing: 0,
  );

  @override
  Widget build(BuildContext context) {
    if (offer.status == 'withdrawn') return const SizedBox.shrink();
    final ownOffer = workerName.isEmpty;
    final parts = <String>[
      if (offer.proposedRate != null)
        'PHP ${offer.proposedRate!.toStringAsFixed(2)} ${rateTypeLabel.toLowerCase()}',
      if (offer.proposedStartDate.length >= 10)
        'starting ${formatJobDate(offer.proposedStartDate.substring(0, 10))}',
    ];
    final style = TextStyle(
      fontSize: 13.12,
      height: 1.5,
      letterSpacing: 0,
      color: ownOffer ? _workerText : GawaGoColors.inkMuted,
    );
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(vertical: 10.4, horizontal: 12.8),
      decoration: BoxDecoration(
        color: ownOffer ? GawaGoColors.leafTint : _householdBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              style: style,
              children: [
                TextSpan(
                  text: ownOffer ? 'You proposed' : '$workerName proposed',
                  style: style.copyWith(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' ${parts.join(' and ')}'),
                if (offer.message.isNotEmpty)
                  TextSpan(text: ' — “${offer.message}”'),
                const TextSpan(text: '. '),
                TextSpan(
                  text: _words[offer.status] ?? offer.status,
                  style: style.copyWith(fontStyle: FontStyle.italic),
                ),
              ],
            ),
          ),
          if (offer.isPending && (onAccept != null || onDecline != null)) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (onAccept != null)
                  FilledButton(
                    onPressed: onAccept,
                    style: FilledButton.styleFrom(
                      backgroundColor: GawaGoColors.primary,
                      foregroundColor: GawaGoColors.onPrimary,
                      minimumSize: const Size(0, 31),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: _buttonShape,
                      textStyle: _buttonText,
                    ),
                    child: const Text('Accept offer'),
                  ),
                if (onDecline != null) ...[
                  if (onAccept != null) const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: onDecline,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: GawaGoColors.ink,
                      side: const BorderSide(color: GawaGoColors.lineStrong),
                      minimumSize: const Size(0, 31),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: _buttonShape,
                      textStyle: _buttonText,
                    ),
                    child: const Text('Decline'),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
