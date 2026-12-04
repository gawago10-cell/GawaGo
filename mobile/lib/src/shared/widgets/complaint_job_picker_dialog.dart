import 'package:flutter/material.dart';

import '../../core/errors/api_error.dart';
import '../../core/theme/gawago_colors.dart';
import '../../features/complaints/data/complaint_models.dart';
import '../../features/complaints/data/complaint_repository.dart';

/// Step one of "File a Complaint" from My Complaints: which job is it about?
/// A complaint is always tied to one job, so the household or worker picks it
/// here rather than hunting for it in My Jobs. The list comes from the
/// backend (the rule the create endpoint enforces); the picked job, with who
/// the complaint could name, goes on to the complaint form.
///
/// Returns the picked job, or null if the dialog was dismissed.
Future<FileableJob?> showComplaintJobPicker({
  required BuildContext context,
  required bool isHousehold,
  ComplaintRepository repository = const ComplaintRepository(),
}) {
  return showDialog<FileableJob>(
    context: context,
    builder: (context) =>
        _ComplaintJobPicker(isHousehold: isHousehold, repository: repository),
  );
}

class _ComplaintJobPicker extends StatefulWidget {
  const _ComplaintJobPicker({
    required this.isHousehold,
    required this.repository,
  });

  final bool isHousehold;
  final ComplaintRepository repository;

  @override
  State<_ComplaintJobPicker> createState() => _ComplaintJobPickerState();
}

class _ComplaintJobPickerState extends State<_ComplaintJobPicker> {
  late final Future<List<FileableJob>> _future = _load();
  int? _selectedId;
  String? _error;

  Future<List<FileableJob>> _load() async {
    final jobs = await widget.repository.getFileableJobs();
    // One job needs no choosing.
    if (jobs.length == 1) _selectedId = jobs.first.id;
    return jobs;
  }

  void _continue(List<FileableJob> jobs) {
    final job = jobs.where((item) => item.id == _selectedId).firstOrNull;
    if (job == null) {
      setState(() => _error = 'Choose the job this complaint is about.');
      return;
    }
    Navigator.of(context).pop(job);
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
        useMaterial3: true,
        fontFamily: GawaGoColors.fontBody,
        colorScheme: ColorScheme.fromSeed(
          seedColor: GawaGoColors.primary,
          brightness: Brightness.light,
        ).copyWith(primary: GawaGoColors.leafDeep),
        dialogTheme: const DialogThemeData(
          backgroundColor: GawaGoColors.surface,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: GawaGoColors.input,
          hintStyle: const TextStyle(
            color: GawaGoColors.textMuted,
            fontWeight: FontWeight.w600,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: GawaGoColors.border),
          ),
        ),
      ),
      child: FutureBuilder<List<FileableJob>>(
        future: _future,
        builder: (context, snapshot) {
          final jobs = snapshot.data;
          return AlertDialog(
            backgroundColor: GawaGoColors.surface,
            title: Row(
              children: [
                const Expanded(
                  child: Text(
                    'File a Complaint',
                    style: TextStyle(
                      color: GawaGoColors.ink,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: GawaGoColors.textMuted),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(child: _body(snapshot, jobs)),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              if (jobs != null && jobs.isNotEmpty)
                FilledButton(
                  onPressed: () => _continue(jobs),
                  style: FilledButton.styleFrom(
                    backgroundColor: GawaGoColors.primary,
                    foregroundColor: GawaGoColors.onPrimary,
                  ),
                  child: const Text('Continue'),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _body(
    AsyncSnapshot<List<FileableJob>> snapshot,
    List<FileableJob>? jobs,
  ) {
    if (snapshot.hasError) {
      return Text(
        friendlyApiError(snapshot.error!),
        style: const TextStyle(color: Colors.red),
      );
    }
    if (jobs == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (jobs.isEmpty) {
      return Text(
        widget.isHousehold
            ? 'A complaint is about a job where someone applied. None of '
                  'your jobs has an applicant yet.'
            : "A complaint is about a job you applied to. You haven't applied "
                  'to any job yet.',
        style: const TextStyle(color: GawaGoColors.textMuted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'A complaint is always about one job. Choose the job, then tell us '
          'what happened.',
          style: TextStyle(color: GawaGoColors.textMuted, fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        Text.rich(
          TextSpan(
            style: const TextStyle(
              color: GawaGoColors.ink,
              fontWeight: FontWeight.w800,
              fontSize: 13.5,
            ),
            children: const [
              TextSpan(text: 'Which job is this about?'),
              TextSpan(
                text: ' *',
                style: TextStyle(color: Colors.red),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<int>(
          initialValue: _selectedId,
          isExpanded: true,
          decoration: const InputDecoration(hintText: 'Select a job...'),
          items: [
            for (final job in jobs)
              DropdownMenuItem(
                value: job.id,
                child: Text(job.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) => setState(() {
            _selectedId = value;
            _error = null;
          }),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.red, fontSize: 12),
            ),
          ),
      ],
    );
  }
}
