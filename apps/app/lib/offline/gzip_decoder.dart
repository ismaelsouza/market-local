import 'dart:typed_data';

import 'gzip_decoder_stub.dart'
    if (dart.library.io) 'gzip_decoder_io.dart'
    as impl;

String decodePossiblyGzippedUtf8(Uint8List bytes) =>
    impl.decodePossiblyGzippedUtf8(bytes);
