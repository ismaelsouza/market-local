import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

@JS('BarcodeDetector')
external JSAny? get _barcodeDetectorCtor;

extension type _JsBarcodeDetector._(JSObject _) implements JSObject {
  external factory _JsBarcodeDetector(_JsBarcodeDetectorOptions options);
  external JSPromise<JSArray<_JsDetectedBarcode>> detect(
    web.HTMLVideoElement source,
  );
}

extension type _JsBarcodeDetectorOptions._(JSObject _) implements JSObject {
  external factory _JsBarcodeDetectorOptions({JSArray<JSString> formats});
}

extension type _JsDetectedBarcode._(JSObject _) implements JSObject {
  external String get rawValue;
}

class WebBarcodeSession {
  WebBarcodeSession({
    required this.cameraActive,
    this.note,
    this.stream,
    this.video,
    this.timer,
  });

  final bool cameraActive;
  final String? note;
  final web.MediaStream? stream;
  final web.HTMLVideoElement? video;
  final Timer? timer;

  void dispose() {
    timer?.cancel();
    if (stream != null) {
      final tracks = stream!.getTracks().toDart;
      for (final track in tracks) {
        track.stop();
      }
    }
    video?.pause();
    video?.srcObject = null;
  }
}

Future<WebBarcodeSession> startBarcodeCameraSession({
  required void Function(String code) onDetected,
}) async {
  try {
    final mediaDevices = web.window.navigator.mediaDevices;
    final constraints = web.MediaStreamConstraints(
      video: {'facingMode': 'environment'}.jsify()!,
    );
    final stream = await mediaDevices.getUserMedia(constraints).toDart;
    final video = web.HTMLVideoElement()
      ..srcObject = stream
      ..autoplay = true
      ..muted = true;
    await video.play().toDart;

    if (_barcodeDetectorCtor == null) {
      return WebBarcodeSession(
        cameraActive: true,
        stream: stream,
        video: video,
        note: 'Camera aberta; navegador sem BarcodeDetector nativo, confirme pelo campo abaixo.',
      );
    }

    final detector = _JsBarcodeDetector(
      _JsBarcodeDetectorOptions(
        formats: ['ean_13'.toJS, 'ean_8'.toJS, 'upc_a'.toJS, 'code_128'.toJS].toJS,
      ),
    );
    final timer = Timer.periodic(const Duration(milliseconds: 350), (_) async {
      try {
        final found = (await detector.detect(video).toDart).toDart;
        if (found.isNotEmpty) {
          final value = found.first.rawValue.trim();
          if (value.isNotEmpty) {
            onDetected(value);
          }
        }
      } on Object catch (_) {
        // Ignora quadro sem deteccao valida.
      }
    });

    return WebBarcodeSession(
      cameraActive: true,
      stream: stream,
      video: video,
      timer: timer,
    );
  } on Object catch (_) {
    return WebBarcodeSession(
      cameraActive: false,
      note: 'Permissao de camera indisponivel; use o campo EAN abaixo.',
    );
  }
}
