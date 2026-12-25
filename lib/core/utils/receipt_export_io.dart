import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<String?> saveReceiptFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  Directory dir;
  if (Platform.isAndroid) {
    final downloads = Directory('/storage/emulated/0/Download');
    dir = await downloads.exists()
        ? downloads
        : await getApplicationDocumentsDirectory();
  } else {
    dir = (await getDownloadsDirectory()) ??
        await getApplicationDocumentsDirectory();
  }

  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<String?> shareReceiptFile({
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
  required String text,
  required String subject,
}) async {
  final tempDir = await getTemporaryDirectory();
  final file = File('${tempDir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);

  await Share.shareXFiles(
    [XFile(file.path, mimeType: mimeType, name: fileName)],
    text: text,
    subject: subject,
  );
  return file.path;
}
