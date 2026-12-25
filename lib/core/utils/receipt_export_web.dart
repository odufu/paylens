import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

Future<String?> saveReceiptFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  final blob = web.Blob(
    [bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  Future<void>.delayed(const Duration(seconds: 2), () {
    web.URL.revokeObjectURL(url);
  });
  return fileName;
}

Future<String?> shareReceiptFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  required String text,
  required String subject,
}) async {
  // Trigger a clean browser download so the user gets the actual PNG/PDF on Web/WASM.
  return saveReceiptFile(bytes: bytes, fileName: fileName, mimeType: mimeType);
}
