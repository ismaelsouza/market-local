import 'dart:typed_data';

Future<void> downloadBytesFileImpl({
  required String fileName,
  required String contentType,
  required Uint8List bytes,
}) async {
  // No-op em ambientes fora da web (ex.: testes headless).
}
