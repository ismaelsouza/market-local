import 'dart:typed_data';

import 'file_downloader_stub.dart'
    if (dart.library.js_interop) 'file_downloader_web.dart'
    as impl;

typedef FileDownloader = Future<void> Function({
  required String fileName,
  required String contentType,
  required Uint8List bytes,
});

Future<void> downloadBytesFile({
  required String fileName,
  required String contentType,
  required Uint8List bytes,
}) =>
    impl.downloadBytesFileImpl(
      fileName: fileName,
      contentType: contentType,
      bytes: bytes,
    );
