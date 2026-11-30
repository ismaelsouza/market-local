import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

String decodePossiblyGzippedUtf8(Uint8List bytes) {
  if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
    return utf8.decode(gzip.decode(bytes));
  }
  return utf8.decode(bytes);
}
