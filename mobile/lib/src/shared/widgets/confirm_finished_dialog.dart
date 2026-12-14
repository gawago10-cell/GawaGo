import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';
import 'app_dialog.dart';
import 'web_form_controls.dart';

const _maxPhotos = 5;
const _maxPhotoBytes = 5 * 1024 * 1024;
const _maxVideoBytes = 10 * 1024 * 1024;
const _maxNote = 500;

/// The worker says the work on a job is finished: an optional note, up to five
/// photos and one short video as proof, as on the web. The household still
/// marks the job done, so this completes nothing. [onSend] throws to keep the
/// dialog open with the reason; true comes back once it was sent.
Future<bool> showConfirmFinishedDialog(
  BuildContext context, {
  required String jobTitle,
  required Future<void> Function({
    required String note,
    required List<String> photoPaths,
    String? videoPath,
  })
  onSend,
}) async {
  final sent = await showAppDialog<bool>(
    context: context,
    builder: (_) => _ConfirmFinishedDialog(jobTitle: jobTitle, onSend: onSend),
  );
  return sent == true;
}

class _ConfirmFinishedDialog extends StatefulWidget {
  const _ConfirmFinishedDialog({required this.jobTitle, required this.onSend});

  final String jobTitle;
  final Future<void> Function({
    required String note,
    required List<String> photoPaths,
    String? videoPath,
  })
  onSend;

  @override
  State<_ConfirmFinishedDialog> createState() => _ConfirmFinishedDialogState();
}

class _ConfirmFinishedDialogState extends State<_ConfirmFinishedDialog> {
  final _note = TextEditingController();
  final List<XFile> _photos = [];
  XFile? _video;
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  // Like the website's file inputs: each pick replaces the photos chosen
  // before, and more than five keeps the first five.
  Future<void> _pickPhotos() async {
    const group = XTypeGroup(
      label: 'Photos',
      extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'],
    );
    final files = await openFiles(acceptedTypeGroups: [group]);
    if (files.isEmpty) return;
    String? message;
    final kept = <XFile>[];
    for (final file in files) {
      if (kept.length >= _maxPhotos) {
        message = 'Attach at most $_maxPhotos photos.';
        break;
      }
      if (await file.length() > _maxPhotoBytes) {
        message = 'Each photo must be 5 MB or smaller.';
        continue;
      }
      kept.add(file);
    }
    if (!mounted) return;
    setState(() {
      _photos
        ..clear()
        ..addAll(kept);
      _error = message;
    });
  }

  Future<void> _pickVideo() async {
    const group = XTypeGroup(
      label: 'Video',
      extensions: ['mp4', 'mov', 'm4v', 'webm'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return;
    if (await file.length() > _maxVideoBytes) {
      if (!mounted) return;
      setState(() {
        _video = null;
        _error = 'The video is over 10 MB. Record a shorter clip.';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _video = file;
      _error = null;
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSend(
        note: _note.text.trim(),
        photoPaths: [for (final photo in _photos) photo.path],
        videoPath: _video?.path,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = friendlyApiError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = appDialogText(14, color: GawaGoColors.inkMuted);
    return AppDialogPanel(
      kicker: 'Confirm work finished',
      title: widget.jobTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'The household is told the work is finished and can check it. '
            'They mark the job done themselves, so the job stays open until '
            'they do. Proof is optional and only they can see it.',
            style: muted,
          ),
          // The web's dialog body is a column with a 16 px gap on top of the
          // elements' own margins: 32 px above a label, 24 below it.
          const SizedBox(height: 32),
          Text('Note (optional)', style: appDialogLabel),
          const SizedBox(height: 24),
          AppDialogTextArea(
            controller: _note,
            hintText: 'What was done, anything the household should know',
            maxLength: _maxNote,
          ),
          const SizedBox(height: 32),
          Text('Photos (optional, up to $_maxPhotos)', style: appDialogLabel),
          const SizedBox(height: 24),
          WebFileBox(
            label: 'Photos (optional, up to $_maxPhotos)',
            multiple: true,
            names: [for (final photo in _photos) photo.name],
            onPick: _sending ? null : _pickPhotos,
          ),
          const SizedBox(height: 32),
          Text('Short video (optional, up to 10 MB)', style: appDialogLabel),
          const SizedBox(height: 24),
          WebFileBox(
            label: 'Short video (optional, up to 10 MB)',
            names: [?_video?.name],
            onPick: _sending ? null : _pickVideo,
          ),
          if (_error != null) ...[
            const SizedBox(height: 24),
            Semantics(
              liveRegion: true,
              child: Text(_error!, style: appDialogText(14, color: appDialogErrorInk)),
            ),
          ],
        ],
      ),
      actions: [
        AppDialogCancelButton(
          label: 'Cancel',
          onPressed: _sending ? null : () => Navigator.pop(context, false),
        ),
        AppDialogActionButton(
          label: _sending ? 'Sending...' : 'Send confirmation',
          onPressed: _sending ? null : _send,
        ),
      ],
    );
  }
}
