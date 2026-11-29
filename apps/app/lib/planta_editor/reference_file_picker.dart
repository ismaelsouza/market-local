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

typedef AcceptedFilePicker = Future<PickedReferenceFile?> Function({
  required String accept,
});

Future<PickedReferenceFile?> pickReferenceFile() => impl.pickReferenceFileImpl();

Future<PickedReferenceFile?> pickFileWithAccept({required String accept}) =>
    impl.pickFileWithAcceptImpl(accept: accept);
