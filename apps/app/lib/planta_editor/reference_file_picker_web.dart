import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'reference_file_picker.dart';

Future<PickedReferenceFile?> pickReferenceFileImpl() =>
    pickFileWithAcceptImpl(accept: 'image/png,image/jpeg,application/pdf');

Future<PickedReferenceFile?> pickFileWithAcceptImpl({
  required String accept,
}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept;

  final completer = Completer<PickedReferenceFile?>();

  void handleCancel(web.Event _) {
    if (!completer.isCompleted) {
      completer.complete(null);
    }
  }

  void handleChange(web.Event _) {
    final files = input.files;
    final web.File? file = files != null && files.length > 0 ? files.item(0) : null;
    if (file == null) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      return;
    }

    file.arrayBuffer().toDart.then((buffer) {
      final Uint8List bytes = buffer.toDart.asUint8List();
      final String normalizedType = _inferContentType(file.name, file.type);
      if (!completer.isCompleted) {
        completer.complete(
          PickedReferenceFile(
            fileName: file.name,
            contentType: normalizedType,
            bytes: bytes,
          ),
        );
      }
    }).catchError((Object _) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    });
  }

  input.addEventListener('change', handleChange.toJS);
  input.addEventListener('cancel', handleCancel.toJS);
  input.click();
  return completer.future;
}

String _inferContentType(String fileName, String rawMime) {
  final mime = rawMime.trim().toLowerCase();
  if (mime.isNotEmpty) {
    return mime;
  }
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.csv')) return 'text/csv';
  if (lower.endsWith('.pdf')) return 'application/pdf';
  return 'application/octet-stream';
}
