import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Hands a downloaded file to the phone's share sheet, where it can be saved
/// to Files, sent or printed: the app's stand-in for the website's browser
/// download.
Future<void> shareDownloadedFile(
  Uint8List bytes, {
  required String name,
  required String mimeType,
  String? subject,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, name: name, mimeType: mimeType)],
      fileNameOverrides: [name],
      subject: subject,
    ),
  );
}
