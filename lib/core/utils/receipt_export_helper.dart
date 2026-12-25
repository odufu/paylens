import 'dart:typed_data';

import 'receipt_export_io.dart'
    if (dart.library.js_interop) 'receipt_export_web.dart' as impl;

/// Cross-platform receipt export helper (Android, iOS, Desktop, and Web/WASM safe).
class ReceiptExportHelper {
  /// Saves bytes to device storage (or triggers an instant browser download on Web).
  /// Returns a user-facing path/status message, or null if unsupported.
  static Future<String?> saveFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) =>
      impl.saveReceiptFile(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
      );

  /// Shares bytes via native OS share sheet (WhatsApp, Email, Telegram, etc.).
  /// On Web, downloads the file cleanly so the user can attach/share it.
  static Future<String?> shareFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String text,
    required String subject,
  }) =>
      impl.shareReceiptFile(
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        text: text,
        subject: subject,
      );
}
