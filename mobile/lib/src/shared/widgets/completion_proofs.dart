import 'package:flutter/material.dart';

import '../../core/theme/gawago_colors.dart';
import '../models/completion_proof.dart';
import '../utils/display_formatters.dart';
import 'auth_video_player.dart';
import 'authenticated_image.dart';

/// What the worker sent when they said the work was finished: who and when,
/// their note, the photos and the video, played in place. Shown to the
/// household on the job and to the worker on their own job, as the web's
/// CompletionProofs does: "**Maria Santos** says the work is finished
/// (December 13, 2026 at 9:26 PM)." and, for the worker, "**You** said ...".
class CompletionProofs extends StatelessWidget {
  const CompletionProofs({
    super.key,
    required this.workerName,
    this.self = false,
    this.confirmedAt = '',
    required this.note,
    required this.proofs,
    this.color = GawaGoColors.inkMuted,
  });

  final String workerName;

  /// The worker reading their own confirmation.
  final bool self;

  /// When the worker said so (the backend's worker_confirmed_at).
  final String confirmedAt;
  final String note;
  final List<CompletionProof> proofs;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final photos = proofs.where((proof) => !proof.isVideo).toList();
    final videos = proofs.where((proof) => proof.isVideo).toList();
    final style = TextStyle(fontSize: 13.12, height: 1.4, color: color);
    final when = formatLongDateTime(parseBackendDateTime(confirmedAt));
    final name = self
        ? 'You'
        : workerName.isNotEmpty
        ? workerName
        : 'The worker';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(
                text:
                    ' ${self ? 'said' : 'says'} the work is finished'
                    '${when.isEmpty ? '' : ' ($when)'}.',
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: style,
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('“$note”', textAlign: TextAlign.center, style: style),
        ],
        if (photos.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final photo in photos)
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE0E0E0)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: GestureDetector(
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => Dialog(
                          child: InteractiveViewer(
                            child: AuthenticatedImage(
                              url: photo.url,
                              fit: BoxFit.contain,
                              unavailableLabel: 'The photo can’t be opened.',
                            ),
                          ),
                        ),
                      ),
                      child: Semantics(
                        button: true,
                        label: 'Work proof photo',
                        child: AuthenticatedImage(
                          url: photo.url,
                          height: 84,
                          unavailableLabel: 'Photo unavailable',
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        for (final video in videos) ...[
          const SizedBox(height: 8),
          AuthVideoPlayer(url: video.url, alignment: Alignment.center),
        ],
      ],
    );
  }
}
