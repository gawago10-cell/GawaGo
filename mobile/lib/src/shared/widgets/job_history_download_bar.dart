import 'package:flutter/material.dart';

import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';
import '../utils/job_history_download.dart';

/// "Download my job history: CSV / PDF" (a worker) or "Download my employer
/// record" (a household), as on the website's My Jobs.
class JobHistoryDownloadBar extends StatefulWidget {
  const JobHistoryDownloadBar({super.key, required this.isHousehold});

  final bool isHousehold;

  @override
  State<JobHistoryDownloadBar> createState() => _JobHistoryDownloadBarState();
}

class _JobHistoryDownloadBarState extends State<JobHistoryDownloadBar> {
  String _busy = '';

  Future<void> _download(String format) async {
    if (_busy.isNotEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = format);
    try {
      await shareJobHistory(format, isHousehold: widget.isHousehold);
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyApiError(error))));
    } finally {
      if (mounted) setState(() => _busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          widget.isHousehold
              ? 'Download my employer record'
              : 'Download my job history',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: GawaGoColors.ink,
          ),
        ),
        // The web's small grey outline buttons (btn-outline-secondary btn-sm).
        for (final format in const ['csv', 'pdf'])
          OutlinedButton(
            onPressed: _busy.isEmpty ? () => _download(format) : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: GawaGoColors.ink,
              side: const BorderSide(color: GawaGoColors.lineStrong),
              padding: const EdgeInsets.symmetric(horizontal: 9.6, vertical: 4),
              minimumSize: const Size(0, 31),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              textStyle: const TextStyle(
                fontFamily: GawaGoColors.fontBody,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(
              _busy == format ? 'Preparing...' : format.toUpperCase(),
            ),
          ),
      ],
    );
  }
}
