import '../../core/api/gawago_api.dart';
import 'share_file.dart';

/// Downloads the signed-in person's own job history (worker) or employer
/// record (household) as "csv" or "pdf" and hands it to the phone's share
/// sheet, so it can be saved to Files, sent or printed (panel feedback,
/// 2026-12-07). The website downloads the same file.
Future<void> shareJobHistory(String format, {required bool isHousehold}) async {
  final extension = format == 'pdf' ? 'pdf' : 'csv';
  final bytes = await GawaGoApi.getBytes(
    '/reports/me/history/?export=$extension',
  );
  // The server's own file names, which the website saves under too.
  final stem = isHousehold
      ? 'gawago-household-record'
      : 'gawago-worker-history';
  await shareDownloadedFile(
    bytes,
    name: '$stem.$extension',
    mimeType: extension == 'pdf' ? 'application/pdf' : 'text/csv',
    subject: isHousehold ? 'GawaGo employer record' : 'GawaGo job history',
  );
}
