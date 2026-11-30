class WebBarcodeSession {
  const WebBarcodeSession({
    required this.cameraActive,
    this.note,
  });

  final bool cameraActive;
  final String? note;

  void dispose() {}
}

Future<WebBarcodeSession> startBarcodeCameraSession({
  required void Function(String code) onDetected,
}) async {
  return const WebBarcodeSession(
    cameraActive: false,
    note: 'Leitura optica nativa disponivel no navegador; informe o EAN manualmente se necessario.',
  );
}
