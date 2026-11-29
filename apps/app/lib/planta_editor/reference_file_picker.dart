import 'dart:typed_data';

import 'reference_file_picker_stub.dart'
    if (dart.library.js_interop) 'reference_file_picker_web.dart'
    as impl;

class PickedReferenceFile {
  const PickedReferenceFile({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  final String fileName;
  final String contentType;
  final Uint8List bytes;
}

typedef ReferenceFilePicker = Future<PickedReferenceFile?> Function();

Future<PickedReferenceFile?> pickReferenceFile() => impl.pickReferenceFileImpl();
