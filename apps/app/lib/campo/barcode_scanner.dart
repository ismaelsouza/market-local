import 'package:flutter/material.dart';

import 'barcode_scanner_stub.dart'
    if (dart.library.js_interop) 'barcode_scanner_web.dart'
    as impl;

typedef BarcodeScanner = Future<String?> Function(BuildContext context);

/// Abre leitor de codigo de barras EAN na camera (com entrada manual assistida de contingencia).
Future<String?> scanBarcodeEan(BuildContext context) async {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => const _BarcodeScannerDialog(),
  );
}

class _BarcodeScannerDialog extends StatefulWidget {
  const _BarcodeScannerDialog();

  @override
  State<_BarcodeScannerDialog> createState() => _BarcodeScannerDialogState();
}

class _BarcodeScannerDialogState extends State<_BarcodeScannerDialog> {
  final _eanCtrl = TextEditingController();
  bool _cameraReady = false;
  String? _statusNote;
  String? _detectedCode;
  impl.WebBarcodeSession? _session;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    final session = await impl.startBarcodeCameraSession(
      onDetected: (code) {
        if (!mounted || _detectedCode != null) return;
        _detectedCode = code;
        Navigator.of(context).pop(code);
      },
    );
    if (!mounted) {
      session.dispose();
      return;
    }
    setState(() {
      _session = session;
      _cameraReady = session.cameraActive;
      _statusNote = session.note;
    });
  }

  @override
  void dispose() {
    _session?.dispose();
    _eanCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('barcode-scanner-dialog'),
      title: const Text('Leitura de Codigo de Barras EAN'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _cameraReady
                ? 'Camera ativa: aponte para o codigo de barras do Produto.'
                : (_statusNote ??
                      'Camera indisponivel neste ambiente; digite ou bipe no campo abaixo.'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('barcode-manual-ean-field'),
            controller: _eanCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Codigo de barras EAN (8 a 14 digitos)',
            ),
          ),
        ],
      ),
      actions: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: ElevatedButton(
            key: const Key('barcode-confirm-btn'),
            onPressed: () {
              final raw = _eanCtrl.text.trim();
              if (raw.isEmpty) return;
              Navigator.of(context).pop(raw);
            },
            child: const Text('Confirmar EAN'),
          ),
        ),
      ],
    );
  }
}
