import 'dart:convert';
import 'dart:typed_data';

String decodePossiblyGzippedUtf8(Uint8List bytes) {
  return utf8.decode(bytes);
}
