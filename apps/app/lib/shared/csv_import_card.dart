import 'package:flutter/material.dart';

import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import 'api_http_client.dart';

class CsvImportCard extends StatelessWidget {
  const CsvImportCard({
    super.key,
    required this.title,
    required this.titleFontSize,
    required this.modeloButtonKey,
    required this.pickButtonKey,
    required this.previewButtonKey,
    required this.confirmButtonKey,
    required this.textFieldKey,
    required this.textFieldLabel,
    required this.textFieldMaxLines,
    required this.controller,
    required this.isBusy,
    required this.canConfirm,
    required this.onDownloadTemplate,
    required this.onPickCsv,
    required this.onPreviewCsv,
    required this.onConfirmCsv,
    required this.onTextChanged,
    this.pendingFileName,
    this.totalRows,
    this.validCount,
    this.errorCount,
    this.errors = const [],
  });

  final String title;
  final double titleFontSize;
  final Key modeloButtonKey;
  final Key pickButtonKey;
  final Key previewButtonKey;
  final Key confirmButtonKey;
  final Key textFieldKey;
  final String textFieldLabel;
  final int textFieldMaxLines;
  final TextEditingController controller;
  final bool isBusy;
  final bool canConfirm;
  final VoidCallback onDownloadTemplate;
  final VoidCallback onPickCsv;
  final VoidCallback onPreviewCsv;
  final VoidCallback onConfirmCsv;
  final ValueChanged<String> onTextChanged;
  final String? pendingFileName;
  final int? totalRows;
  final int? validCount;
  final int? errorCount;
  final List<CsvLineError> errors;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: WayfinderTypography.display(fontSize: titleFontSize),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: modeloButtonKey,
                  onPressed: isBusy ? null : onDownloadTemplate,
                  child: const Text('Baixar Planilha Modelo'),
                ),
                OutlinedButton(
                  key: pickButtonKey,
                  onPressed: isBusy ? null : onPickCsv,
                  child: const Text('Selecionar CSV'),
                ),
                OutlinedButton(
                  key: previewButtonKey,
                  onPressed: isBusy ? null : onPreviewCsv,
                  child: const Text('Pre-visualizar Validacao'),
                ),
                ElevatedButton(
                  key: confirmButtonKey,
                  onPressed: canConfirm ? onConfirmCsv : null,
                  child: const Text('Confirmar Importacao'),
                ),
              ],
            ),
            if (pendingFileName != null) ...[
              const SizedBox(height: 6),
              Text(
                'Arquivo: $pendingFileName',
                style: WayfinderTypography.telemetry(fontSize: 11),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              key: textFieldKey,
              controller: controller,
              maxLines: textFieldMaxLines,
              decoration: InputDecoration(
                labelText: textFieldLabel,
                isDense: true,
              ),
              onChanged: onTextChanged,
            ),
            if (totalRows != null &&
                validCount != null &&
                errorCount != null) ...[
              const SizedBox(height: 10),
              Text(
                'Resumo: $totalRows linha(s) · $validCount valida(s) · $errorCount erro(s)',
                style: WayfinderTypography.telemetry(
                  fontSize: 12,
                  color: errorCount! > 0
                      ? WayfinderTokens.statusError
                      : WayfinderTokens.statusOk,
                ),
              ),
              const SizedBox(height: 6),
              for (final err in errors)
                Text(
                  'Linha ${err.line}: ${err.reason}',
                  style: WayfinderTypography.body(
                    fontSize: 12,
                    color: WayfinderTokens.statusError,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
