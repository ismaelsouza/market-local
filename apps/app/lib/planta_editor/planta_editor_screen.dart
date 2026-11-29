import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:planta_core/planta_core.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../design_system/wayfinder_theme.dart';
import '../design_system/wayfinder_tokens.dart';
import 'file_downloader.dart';
import 'planta_api_client.dart';
import 'planta_canvas.dart';
import 'planta_editor_controller.dart';
import 'reference_file_picker.dart';

class PlantaEditorScreen extends StatefulWidget {
  const PlantaEditorScreen({
    super.key,
    required this.loja,
    required this.apiClient,
    required this.sessionController,
    this.referenceFilePicker,
    this.fileDownloader,
  });

  final LojaSummary loja;
  final PlantaApiClient apiClient;
  final AdminSessionController sessionController;
  final ReferenceFilePicker? referenceFilePicker;
  final FileDownloader? fileDownloader;

  @override
  State<PlantaEditorScreen> createState() => _PlantaEditorScreenState();
}

class _PlantaEditorScreenState extends State<PlantaEditorScreen> {
  late final PlantaEditorController _controller;
  final _latCtrl = TextEditingController();
  final _lonCtrl = TextEditingController();
  final _azimuteCtrl = TextEditingController();
  final _rulerDistCtrl = TextEditingController(text: '10');

  GeorreferenciamentoAfim? _lastSyncedGeoref;
  bool _hasSyncedGeorefOnce = false;
  String? _georefError;

  Uint8List? _decodedForBytes;
  ui.Image? _decodedReferenceImage;
  Size? _pdfSheetSizePx;
  int _decodeToken = 0;

  @override
  void initState() {
    super.initState();
    _controller = PlantaEditorController(
      loja: widget.loja,
      apiClient: widget.apiClient,
      sessionController: widget.sessionController,
    );
    _controller.addListener(_onControllerChanged);
    _controller.loadWorkspace();
  }

  void _onControllerChanged() {
    _syncGeorefFields();
    _syncReferenceImage();
  }

  void _syncGeorefFields() {
    final georef = _controller.document.georreferenciamento;
    if (!_hasSyncedGeorefOnce || georef != _lastSyncedGeoref) {
      _hasSyncedGeorefOnce = true;
      _lastSyncedGeoref = georef;
      if (georef != null) {
        _latCtrl.text = georef.latitude.toString();
        _lonCtrl.text = georef.longitude.toString();
        _azimuteCtrl.text = georef.azimute.toString();
      } else {
        _latCtrl.clear();
        _lonCtrl.clear();
        _azimuteCtrl.clear();
      }
      _georefError = null;
    }
  }

  void _syncReferenceImage() {
    final bytes = _controller.referenceBytes;
    final contentType = _controller.referenceContentType;
    if (identical(bytes, _decodedForBytes)) {
      return;
    }
    _decodedForBytes = bytes;
    if (bytes == null) {
      _decodeToken++;
      _pdfSheetSizePx = null;
      final previous = _decodedReferenceImage;
      if (previous != null && mounted) {
        setState(() {
          _decodedReferenceImage = null;
        });
      } else {
        _decodedReferenceImage = null;
      }
      previous?.dispose();
      return;
    }

    if (contentType == 'application/pdf') {
      _decodeToken++;
      _pdfSheetSizePx = _parsePdfMediaBoxSize(bytes);
      final previous = _decodedReferenceImage;
      if (previous != null && mounted) {
        setState(() {
          _decodedReferenceImage = null;
        });
      } else {
        _decodedReferenceImage = null;
      }
      previous?.dispose();
      return;
    }

    _pdfSheetSizePx = null;
    if (contentType != 'image/png' && contentType != 'image/jpeg') {
      _decodeToken++;
      final previous = _decodedReferenceImage;
      if (previous != null && mounted) {
        setState(() {
          _decodedReferenceImage = null;
        });
      } else {
        _decodedReferenceImage = null;
      }
      previous?.dispose();
      return;
    }
    _decodeReferenceImage(bytes);
  }

  static Size _parsePdfMediaBoxSize(Uint8List bytes) {
    final int limit = bytes.length > 65536 ? 65536 : bytes.length;
    final String text = String.fromCharCodes(bytes.sublist(0, limit));
    final RegExpMatch? match = RegExp(
      r'/MediaBox\s*\[\s*(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s*\]',
    ).firstMatch(text);
    if (match != null) {
      final double x0 = double.tryParse(match.group(1)!) ?? 0;
      final double y0 = double.tryParse(match.group(2)!) ?? 0;
      final double x1 = double.tryParse(match.group(3)!) ?? 0;
      final double y1 = double.tryParse(match.group(4)!) ?? 0;
      final double w = (x1 - x0).abs();
      final double h = (y1 - y0).abs();
      if (w >= 100 && w <= 4000 && h >= 100 && h <= 4000) {
        return Size(w, h);
      }
    }
    return const Size(800, 600);
  }

  Future<void> _decodeReferenceImage(Uint8List bytes) async {
    final int token = ++_decodeToken;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame;
      try {
        frame = await codec.getNextFrame();
      } finally {
        codec.dispose();
      }
      if (!mounted || token != _decodeToken) {
        frame.image.dispose();
        return;
      }
      final previous = _decodedReferenceImage;
      setState(() {
        _decodedReferenceImage = frame.image;
      });
      previous?.dispose();
    } on Exception catch (_) {
      if (!mounted || token != _decodeToken) return;
      final previous = _decodedReferenceImage;
      setState(() {
        _decodedReferenceImage = null;
      });
      previous?.dispose();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _decodedReferenceImage?.dispose();
    _latCtrl.dispose();
    _lonCtrl.dispose();
    _azimuteCtrl.dispose();
    _rulerDistCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleDownloadAnchorsPdf() async {
    final file = await _controller.fetchAnchorsPdf();
    if (file == null) return;
    final downloader = widget.fileDownloader ?? downloadBytesFile;
    await downloader(
      fileName: 'ancoras-${widget.loja.codigo}.pdf',
      contentType: file.contentType,
      bytes: file.bytes,
    );
  }

  Future<void> _handleDownloadEntryPosterPdf() async {
    final file = await _controller.fetchEntryPosterPdf();
    if (file == null) return;
    final downloader = widget.fileDownloader ?? downloadBytesFile;
    await downloader(
      fileName: 'cartaz-entrada-${widget.loja.codigo}.pdf',
      contentType: file.contentType,
      bytes: file.bytes,
    );
  }

  Future<void> _openParallelAislesWizard() async {
    final config = await showDialog<
        ({
          double largura,
          double profundidade,
          int corredores,
          double larguraCorredor,
        })>(
      context: context,
      builder: (_) => const _ParallelAislesWizardDialog(),
    );

    if (!mounted || config == null || config.corredores < 1) return;
    _controller.applyParallelAislesWizard(
      larguraLoja: config.largura,
      profundidadeLoja: config.profundidade,
      quantidadeCorredores: config.corredores,
      larguraCorredor: config.larguraCorredor,
    );
  }

  Future<void> _openReferenceCalibrationDialog() async {
    final result = await showDialog<_ReferenceDialogResult>(
      context: context,
      builder: (_) => _ReferenceCalibrationDialog(
        picker: widget.referenceFilePicker ?? pickReferenceFile,
      ),
    );

    if (!mounted || result == null) return;
    if (result.startInteractiveRuler) {
      _controller.startRulerCalibration(result.file);
      return;
    }

    await _controller.uploadAndCalibrateReference(
      fileName: result.file.fileName,
      contentType: result.file.contentType,
      bytes: result.file.bytes,
      pontoAPx: MetricPoint(result.ax, result.ay),
      pontoBPx: MetricPoint(result.bx, result.by),
      distanciaMetros: result.distanciaMetros,
    );
  }

  Future<void> _confirmRemovePosicao(GeneratedPosicao pos) async {
    final impactCount = await _controller.previewPosicaoRemovalImpact([pos.id]);
    if (!mounted || impactCount == null) return;

    final confirmed = await _showRemovalImpactDialog(
      title: 'Remover Posicao ${pos.codigo}?',
      impactedCount: impactCount,
      confirmButtonKey: const Key('confirm-remove-posicao-btn'),
    );

    if (confirmed == true) {
      await _controller.confirmAndRemovePosicoes(
        gondolaId: pos.gondolaId,
        posicaoIds: [pos.id],
      );
    }
  }

  Future<bool?> _showRemovalImpactDialog({
    required String title,
    required int impactedCount,
    required Key confirmButtonKey,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(
          '$impactedCount Produto(s) perderao localizacao e permanecerao disponiveis sem Alocacao.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            key: confirmButtonKey,
            style: ElevatedButton.styleFrom(
              backgroundColor: WayfinderTokens.statusError,
              foregroundColor: WayfinderTokens.paper0,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirmar Remocao'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSaveDraft() async {
    final outcome = await _controller.saveDraft();
    final impacted = outcome.requiresRemovalConfirmationCount;
    if (!mounted || impacted == null) return;

    final confirmed = await _showRemovalImpactDialog(
      title: 'Confirmar remocao de Posicao(oes)?',
      impactedCount: impacted,
      confirmButtonKey: const Key('confirm-save-removal-btn'),
    );
    if (confirmed == true) {
      await _controller.saveDraft(confirmarRemocaoPosicoes: true);
    }
  }

  Future<void> _handlePublish() async {
    final outcome = await _controller.publish();
    final impacted = outcome.requiresRemovalConfirmationCount;
    if (!mounted || impacted == null) return;

    final confirmed = await _showRemovalImpactDialog(
      title: 'Confirmar remocao antes de publicar?',
      impactedCount: impacted,
      confirmButtonKey: const Key('confirm-publish-removal-btn'),
    );
    if (confirmed == true) {
      await _controller.publish(confirmarRemocaoPosicoes: true);
    }
  }

  void _applyGeorreferenciamento() {
    final lat = double.tryParse(_latCtrl.text.trim());
    final lon = double.tryParse(_lonCtrl.text.trim());
    final az = double.tryParse(_azimuteCtrl.text.trim());
    if (lat == null ||
        lon == null ||
        az == null ||
        lat < -90 ||
        lat > 90 ||
        lon < -180 ||
        lon > 180 ||
        az < 0 ||
        az >= 360) {
      setState(() {
        _georefError =
            'Informe lat [-90, 90], lon [-180, 180] e azimute [0, 360).';
      });
      return;
    }
    setState(() {
      _georefError = null;
    });
    _controller.updateGeorreferenciamento(
      GeorreferenciamentoAfim(latitude: lat, longitude: lon, azimute: az),
    );
  }

  void _clearGeorreferenciamento() {
    setState(() {
      _georefError = null;
    });
    _controller.updateGeorreferenciamento(null);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final report = _controller.validation;
        final selected = _controller.selectedBlock;
        final posicoes = _controller.posicoes;

        final compactActionStyle = TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 36),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 8,
            backgroundColor: WayfinderTokens.ink950,
            foregroundColor: WayfinderTokens.paper0,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'EDITOR 2D · ${widget.loja.codigo} ${widget.loja.nome}',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: WayfinderTypography.display(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: WayfinderTokens.paper0,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: WayfinderTokens.signalVolt,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'versao_planta ${_controller.versaoPlanta}',
                    style: WayfinderTypography.telemetry(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: WayfinderTokens.ink950,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                key: const Key('wizard-corredores-btn'),
                style: compactActionStyle,
                onPressed: _controller.isBusy ? null : _openParallelAislesWizard,
                child: Text(
                  'Assistente Corredores',
                  style: WayfinderTypography.body(
                    color: WayfinderTokens.paper0,
                    fontSize: 12,
                  ),
                ),
              ),
              TextButton(
                key: const Key('download-ancoras-pdf-btn'),
                style: compactActionStyle,
                onPressed: _controller.isBusy ? null : _handleDownloadAnchorsPdf,
                child: Text(
                  'PDF Ancoras A4',
                  style: WayfinderTypography.body(
                    color: WayfinderTokens.paper0,
                    fontSize: 12,
                  ),
                ),
              ),
              TextButton(
                key: const Key('download-cartaz-entrada-btn'),
                style: compactActionStyle,
                onPressed: _controller.isBusy ? null : _handleDownloadEntryPosterPdf,
                child: Text(
                  'Cartaz Entrada A4',
                  style: WayfinderTypography.body(
                    color: WayfinderTokens.paper0,
                    fontSize: 12,
                  ),
                ),
              ),
              TextButton(
                key: const Key('reference-bg-btn'),
                style: compactActionStyle,
                onPressed: _controller.isBusy
                    ? null
                    : _openReferenceCalibrationDialog,
                child: Text(
                  'Fundo Imagem/PDF',
                  style: WayfinderTypography.body(
                    color: WayfinderTokens.paper0,
                    fontSize: 12,
                  ),
                ),
              ),
              TextButton(
                key: const Key('planta-save-btn'),
                style: compactActionStyle,
                onPressed: _controller.isBusy ? null : _handleSaveDraft,
                child: Text(
                  'Salvar Rascunho',
                  style: WayfinderTypography.body(
                    color: WayfinderTokens.signalVolt,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: ElevatedButton(
                  key: const Key('planta-publish-btn'),
                  onPressed: _controller.isBusy || !report.canPublish
                      ? null
                      : _handlePublish,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: WayfinderTokens.signalVolt,
                    foregroundColor: WayfinderTokens.ink950,
                  ),
                  child: const Text('Publicar'),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              _buildValidationBanner(report),
              if (_controller.suggestions.isNotEmpty)
                Container(
                  key: const Key('anchor-suggestions-banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  color: WayfinderTokens.suggestionIndigo.withValues(alpha: 0.10),
                  child: Text(
                    'Sugestoes opcionais de Ancoras (${_controller.suggestions.length}) para leituras mais precisas (nao bloqueiam publicacao): toque em um circulo roxo tracejado na Planta para posicionar em 1 toque (distancia minima 2,5 m das Ancoras ativas).',
                    style: WayfinderTypography.body(
                      fontSize: 12,
                      color: WayfinderTokens.suggestionIndigo,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (_controller.errorMessage != null ||
                  _controller.statusMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Text(
                    _controller.errorMessage ?? _controller.statusMessage!,
                    style: WayfinderTypography.body(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _controller.errorMessage != null
                          ? WayfinderTokens.statusError
                          : WayfinderTokens.statusOk,
                    ),
                  ),
                ),
              if (_controller.isCalibratingRuler) _buildCanvasRulerBar(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 220,
                        child: _buildLeftPaletteAndBlocks(selected),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: PlantaCanvas(
                                document: _controller.document,
                                posicoes: posicoes,
                                validation: report,
                                referenciaFundo: _controller.referenciaFundo,
                                referenceImage: _decodedReferenceImage,
                                pendingReferenceFileName:
                                    _controller.pendingReferenceFile?.fileName,
                                referenceContentType:
                                    _controller.referenceContentType,
                                pdfSheetSizePx: _pdfSheetSizePx,
                                selectedBlockId: _controller.selectedBlockId,
                                isCalibratingRuler:
                                    _controller.isCalibratingRuler,
                                rulerPointA: _controller.rulerPointA,
                                rulerPointB: _controller.rulerPointB,
                                anchorSuggestions: _controller.suggestions,
                                onRulerTap: _controller.recordRulerPoint,
                                onAcceptSuggestion:
                                    _controller.acceptAnchorSuggestion,
                                onSelectBlock: _controller.selectBlock,
                                onMoveBlock: _controller.moveBlock,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildVersionsStrip(),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 320,
                        child: _buildRightInspector(selected, posicoes, report),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCanvasRulerBar() {
    final pA = _controller.rulerPointA;
    final pB = _controller.rulerPointB;
    final file = _controller.pendingReferenceFile;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      color: WayfinderTokens.signalVoltTint,
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Regua (${file?.fileName ?? ''}) · Ponto A: ${pA == null ? '-' : '(${pA.x.toStringAsFixed(0)}, ${pA.y.toStringAsFixed(0)})'} · Ponto B: ${pB == null ? '-' : '(${pB.x.toStringAsFixed(0)}, ${pB.y.toStringAsFixed(0)})'}',
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: WayfinderTypography.telemetry(fontSize: 11),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 120,
            child: TextField(
              key: const Key('canvas-ruler-dist-field'),
              controller: _rulerDistCtrl,
              decoration: const InputDecoration(
                labelText: 'Distancia (m)',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            key: const Key('canvas-ruler-confirm-btn'),
            onPressed: _controller.isBusy
                ? null
                : () {
                    final dist = double.tryParse(_rulerDistCtrl.text.trim()) ?? 0;
                    _controller.finishRulerCalibration(dist);
                  },
            child: const Text('Confirmar Calibracao'),
          ),
          const SizedBox(width: 6),
          TextButton(
            key: const Key('canvas-ruler-cancel-btn'),
            onPressed: _controller.cancelRulerCalibration,
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );
  }

  Widget _buildValidationBanner(ValidationReport report) {
    final hasErrors = report.errors.isNotEmpty;
    final hasWarnings = report.warnings.isNotEmpty;
    final Color bg = hasErrors
        ? WayfinderTokens.statusErrorTint
        : (hasWarnings
              ? WayfinderTokens.statusWarnTint
              : WayfinderTokens.statusOkTint);
    final Color fg = hasErrors
        ? WayfinderTokens.statusError
        : (hasWarnings
              ? WayfinderTokens.statusWarn
              : WayfinderTokens.statusOk);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      color: bg,
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${report.errors.length} bloqueio(s) · ${report.warnings.length} alerta(s)',
            style: WayfinderTypography.telemetry(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
          if (report.errors.isNotEmpty)
            Text(
              report.errors.first.message,
              style: WayfinderTypography.body(fontSize: 12, color: fg),
            )
          else if (report.warnings.isNotEmpty)
            Text(
              report.warnings.first.message,
              style: WayfinderTypography.body(fontSize: 12, color: fg),
            ),
        ],
      ),
    );
  }

  Widget _buildLeftPaletteAndBlocks(PlantaBlock? selected) {
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Paleta Fechada (6)',
              style: WayfinderTypography.display(fontSize: 13),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final type in PlantaBlockType.values)
                  OutlinedButton(
                    key: Key('palette-add-${type.wireName}'),
                    onPressed: () => _controller.addBlock(type),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                    ),
                    child: Text(
                      _blockTypeLabel(type),
                      style: WayfinderTypography.telemetry(fontSize: 10),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ElevatedButton(
              key: const Key('rotate-block-90-btn'),
              onPressed: selected == null
                  ? null
                  : _controller.rotateSelectedBlock90,
              child: const Text('Rotacionar +90°'),
            ),
            const Divider(height: 16),
            Text(
              'Blocos (${_controller.document.blocks.length})',
              style: WayfinderTypography.display(fontSize: 13),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: ListView(
                children: [
                  for (final block in _controller.document.blocks)
                    InkWell(
                      key: Key('select-block-${block.id}'),
                      onTap: () => _controller.selectBlock(block.id),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: block.id == _controller.selectedBlockId
                              ? WayfinderTokens.signalVoltTint
                              : WayfinderTokens.paper50,
                          border: Border.all(
                            color: block.id == _controller.selectedBlockId
                                ? WayfinderTokens.ink950
                                : WayfinderTokens.paper200,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _blockSummaryText(block),
                          style: WayfinderTypography.telemetry(fontSize: 11),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVersionsStrip() {
    final versoes = _controller.versoes;
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Versoes publicadas (ultimas 5):',
              style: WayfinderTypography.display(fontSize: 12),
            ),
            if (versoes.isEmpty)
              Text(
                'Nenhuma versao publicada ainda.',
                style: WayfinderTypography.body(fontSize: 12),
              )
            else
              for (final v in versoes)
                OutlinedButton(
                  key: Key('rollback-versao-${v.versaoPlanta}'),
                  onPressed: _controller.isBusy
                      ? null
                      : () => _controller.rollbackTo(v.versaoPlanta),
                  child: Text('Reverter v${v.versaoPlanta}'),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildRightInspector(
    PlantaBlock? selected,
    List<GeneratedPosicao> posicoes,
    ValidationReport report,
  ) {
    return Material(
      color: WayfinderTokens.paper0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: WayfinderTokens.paper200, width: 1.5),
        borderRadius: BorderRadius.circular(10),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (selected != null) ...[
              _BlockInspectorForm(
                key: ValueKey(selected.id),
                block: selected,
                onApply: _controller.updateBlock,
                onDelete: () => _controller.removeBlock(selected.id),
                onDeactivateAnchor: selected is AnchorBlock
                    ? _controller.deactivateSelectedAnchor
                    : null,
              ),
              const Divider(height: 16),
            ],
            Text(
              'Posicoes Geradas (${posicoes.length})',
              style: WayfinderTypography.display(fontSize: 13),
            ),
            const SizedBox(height: 6),
            if (posicoes.isEmpty)
              Text(
                'Adicione um gondola_run para gerar Posicoes automaticamente.',
                style: WayfinderTypography.body(fontSize: 12),
              )
            else
              SizedBox(
                height: 180,
                child: ListView.builder(
                  itemCount: posicoes.length,
                  itemBuilder: (context, index) {
                    final pos = posicoes[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: WayfinderTokens.paper50,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: WayfinderTokens.paper200),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${pos.codigo} (${pos.parada.x.toStringAsFixed(2)}, ${pos.parada.y.toStringAsFixed(2)})',
                              style: WayfinderTypography.telemetry(fontSize: 11),
                            ),
                          ),
                          TextButton(
                            key: Key('remove-posicao-${pos.id}'),
                            onPressed: _controller.isBusy
                                ? null
                                : () => _confirmRemovePosicao(pos),
                            child: const Text('Remover'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            const Divider(height: 16),
            Text(
              'Georreferenciamento Afim (Opcional)',
              style: WayfinderTypography.display(fontSize: 12),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('georef-lat-field'),
                    controller: _latCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Lat',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    key: const Key('georef-lon-field'),
                    controller: _lonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Lon',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    key: const Key('georef-azimute-field'),
                    controller: _azimuteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Azim.',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            if (_georefError != null) ...[
              const SizedBox(height: 4),
              Text(
                _georefError!,
                style: WayfinderTypography.body(
                  fontSize: 11,
                  color: WayfinderTokens.statusError,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('georef-apply-btn'),
                    onPressed: _applyGeorreferenciamento,
                    child: const Text('Aplicar Georref.'),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  key: const Key('georef-clear-btn'),
                  onPressed: _clearGeorreferenciamento,
                  child: const Text('Limpar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _blockTypeLabel(PlantaBlockType type) {
    return switch (type) {
      PlantaBlockType.walkableBoundary => 'Perimetro',
      PlantaBlockType.opening => 'Abertura',
      PlantaBlockType.gondolaRun => 'Gondola',
      PlantaBlockType.fixtureBlock => 'Obstaculo',
      PlantaBlockType.section => 'Secao',
      PlantaBlockType.anchor => 'Ancora',
    };
  }

  static String _blockSummaryText(PlantaBlock block) {
    return switch (block) {
      final WalkableBoundaryBlock b => '${b.id} · ${b.width}x${b.height}m',
      final OpeningBlock b => '${b.id} · ${b.kind.wireName} · ${b.rotation}°',
      final GondolaRunBlock b => '${b.id} · ${b.corredor} · ${b.rotation}°',
      final FixtureBlock b => '${b.id} · ${b.kind.wireName} · ${b.rotation}°',
      final SectionBlock b => '${b.id} · ${b.nome}',
      final AnchorBlock b =>
        '${b.codigo} · ${b.ativa ? 'ativa' : 'inativa'} · ${b.rotation}°',
    };
  }
}

class _BlockInspectorForm extends StatefulWidget {
  const _BlockInspectorForm({
    super.key,
    required this.block,
    required this.onApply,
    required this.onDelete,
    this.onDeactivateAnchor,
  });

  final PlantaBlock block;
  final ValueChanged<PlantaBlock> onApply;
  final VoidCallback onDelete;
  final VoidCallback? onDeactivateAnchor;

  @override
  State<_BlockInspectorForm> createState() => _BlockInspectorFormState();
}

class _BlockInspectorFormState extends State<_BlockInspectorForm> {
  final _xCtrl = TextEditingController();
  final _yCtrl = TextEditingController();
  final _wCtrl = TextEditingController();
  final _hCtrl = TextEditingController();
  final _textACtrl = TextEditingController();
  final _textBCtrl = TextEditingController();
  final _modulosCtrl = TextEditingController();
  final _tamanhoCmCtrl = TextEditingController();

  OpeningKind _openingKind = OpeningKind.entradaPrincipal;
  GondolaLados _gondolaLados = GondolaLados.ambos;
  FixtureKind _fixtureKind = FixtureKind.ilha;
  AnchorFamily _anchorFamilia = AnchorFamily.tagStandard41h12;
  bool _anchorAtiva = true;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _loadFromBlock(widget.block);
  }

  @override
  void didUpdateWidget(covariant _BlockInspectorForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block != widget.block) {
      _loadFromBlock(widget.block);
    }
  }

  void _loadFromBlock(PlantaBlock block) {
    _validationError = null;
    switch (block) {
      case final WalkableBoundaryBlock b:
        _xCtrl.text = b.x.toString();
        _yCtrl.text = b.y.toString();
        _wCtrl.text = b.width.toString();
        _hCtrl.text = b.height.toString();
        _textACtrl.text = b.label ?? '';
      case final OpeningBlock b:
        _xCtrl.text = b.x.toString();
        _yCtrl.text = b.y.toString();
        _wCtrl.text = b.width.toString();
        _openingKind = b.kind;
        _textACtrl.text = b.label ?? '';
      case final GondolaRunBlock b:
        _xCtrl.text = b.x.toString();
        _yCtrl.text = b.y.toString();
        _wCtrl.text = b.length.toString();
        _hCtrl.text = b.depth.toString();
        _textACtrl.text = b.corredor;
        _modulosCtrl.text = b.modulos.toString();
        _gondolaLados = b.lados;
        _textBCtrl.text = b.secaoId ?? '';
      case final FixtureBlock b:
        _xCtrl.text = b.x.toString();
        _yCtrl.text = b.y.toString();
        _wCtrl.text = b.width.toString();
        _hCtrl.text = b.height.toString();
        _fixtureKind = b.kind;
        _textACtrl.text = b.label ?? '';
      case final SectionBlock b:
        _xCtrl.text = b.x.toString();
        _yCtrl.text = b.y.toString();
        _wCtrl.text = b.width.toString();
        _hCtrl.text = b.height.toString();
        _textACtrl.text = b.nome;
        _textBCtrl.text = b.corHex ?? '';
      case final AnchorBlock b:
        _xCtrl.text = b.x.toString();
        _yCtrl.text = b.y.toString();
        _textACtrl.text = b.codigo;
        _tamanhoCmCtrl.text = b.tamanhoCm.toString();
        _anchorFamilia = b.familia;
        _anchorAtiva = b.ativa;
    }
  }

  @override
  void dispose() {
    _xCtrl.dispose();
    _yCtrl.dispose();
    _wCtrl.dispose();
    _hCtrl.dispose();
    _textACtrl.dispose();
    _textBCtrl.dispose();
    _modulosCtrl.dispose();
    _tamanhoCmCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final x = double.tryParse(_xCtrl.text.trim());
    final y = double.tryParse(_yCtrl.text.trim());
    if (x == null || y == null) {
      setState(() => _validationError = 'Coordenadas X e Y invalidas.');
      return;
    }

    final PlantaBlock? updated = switch (widget.block) {
      final WalkableBoundaryBlock b => _buildBoundary(b, x, y),
      final OpeningBlock b => _buildOpening(b, x, y),
      final GondolaRunBlock b => _buildGondola(b, x, y),
      final FixtureBlock b => _buildFixture(b, x, y),
      final SectionBlock b => _buildSection(b, x, y),
      final AnchorBlock b => _buildAnchor(b, x, y),
    };
    if (updated == null) return;

    setState(() => _validationError = null);
    widget.onApply(updated);
  }

  WalkableBoundaryBlock? _buildBoundary(
    WalkableBoundaryBlock b,
    double x,
    double y,
  ) {
    final w = double.tryParse(_wCtrl.text.trim());
    final h = double.tryParse(_hCtrl.text.trim());
    if (w == null || w <= 0 || h == null || h <= 0) {
      setState(() => _validationError = 'Largura e altura devem ser > 0.');
      return null;
    }
    final label = _textACtrl.text.trim();
    return b.copyWith(
      x: x,
      y: y,
      width: w,
      height: h,
      label: label.isEmpty ? null : label,
      clearLabel: label.isEmpty,
    );
  }

  OpeningBlock? _buildOpening(OpeningBlock b, double x, double y) {
    final w = double.tryParse(_wCtrl.text.trim());
    if (w == null || w <= 0) {
      setState(() => _validationError = 'Largura deve ser > 0.');
      return null;
    }
    final label = _textACtrl.text.trim();
    return b.copyWith(
      x: x,
      y: y,
      width: w,
      kind: _openingKind,
      label: label.isEmpty ? null : label,
      clearLabel: label.isEmpty,
    );
  }

  GondolaRunBlock? _buildGondola(GondolaRunBlock b, double x, double y) {
    final length = double.tryParse(_wCtrl.text.trim());
    final depth = double.tryParse(_hCtrl.text.trim());
    final modulos = int.tryParse(_modulosCtrl.text.trim());
    final corredor = _textACtrl.text.trim();
    if (length == null ||
        length <= 0 ||
        depth == null ||
        depth <= 0 ||
        modulos == null ||
        modulos < 1 ||
        corredor.isEmpty) {
      setState(() {
        _validationError =
            'Informe corredor, comprimento/profundidade > 0 e modulos >= 1.';
      });
      return null;
    }
    final secao = _textBCtrl.text.trim();
    return b.copyWith(
      x: x,
      y: y,
      length: length,
      depth: depth,
      corredor: corredor,
      modulos: modulos,
      lados: _gondolaLados,
      secaoId: secao.isEmpty ? null : secao,
      clearSecaoId: secao.isEmpty,
    );
  }

  FixtureBlock? _buildFixture(FixtureBlock b, double x, double y) {
    final w = double.tryParse(_wCtrl.text.trim());
    final h = double.tryParse(_hCtrl.text.trim());
    if (w == null || w <= 0 || h == null || h <= 0) {
      setState(() => _validationError = 'Dimensoes devem ser > 0.');
      return null;
    }
    final label = _textACtrl.text.trim();
    return b.copyWith(
      x: x,
      y: y,
      width: w,
      height: h,
      kind: _fixtureKind,
      label: label.isEmpty ? null : label,
      clearLabel: label.isEmpty,
    );
  }

  SectionBlock? _buildSection(SectionBlock b, double x, double y) {
    final w = double.tryParse(_wCtrl.text.trim());
    final h = double.tryParse(_hCtrl.text.trim());
    final nome = _textACtrl.text.trim();
    if (w == null || w <= 0 || h == null || h <= 0 || nome.isEmpty) {
      setState(() => _validationError = 'Informe nome e dimensoes > 0.');
      return null;
    }
    final cor = _textBCtrl.text.trim();
    return b.copyWith(
      x: x,
      y: y,
      width: w,
      height: h,
      nome: nome,
      corHex: cor.isEmpty ? null : cor,
      clearCorHex: cor.isEmpty,
    );
  }

  AnchorBlock? _buildAnchor(AnchorBlock b, double x, double y) {
    final codigo = _textACtrl.text.trim();
    final tamanhoCm = double.tryParse(_tamanhoCmCtrl.text.trim());
    if (codigo.isEmpty) {
      setState(() => _validationError = 'Codigo da Ancora e obrigatorio.');
      return null;
    }
    if (tamanhoCm == null || tamanhoCm < 12 || tamanhoCm > 15) {
      setState(() {
        _validationError = 'Tamanho da Ancora deve ficar entre 12 e 15 cm.';
      });
      return null;
    }
    return b.copyWith(
      x: x,
      y: y,
      codigo: codigo,
      tamanhoCm: tamanhoCm,
      familia: _anchorFamilia,
      ativa: _anchorAtiva,
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.block;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Inspetor · ${b.id}',
          style: WayfinderTypography.display(fontSize: 13),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('inspector-x-field'),
                controller: _xCtrl,
                decoration: const InputDecoration(
                  labelText: 'X (m)',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                key: const Key('inspector-y-field'),
                controller: _yCtrl,
                decoration: const InputDecoration(
                  labelText: 'Y (m)',
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (b is WalkableBoundaryBlock) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inspector-width-field'),
                  controller: _wCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Largura (m)',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('inspector-height-field'),
                  controller: _hCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Altura (m)',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('inspector-label-field'),
            controller: _textACtrl,
            decoration: const InputDecoration(
              labelText: 'Rotulo',
              isDense: true,
            ),
          ),
        ] else if (b is OpeningBlock) ...[
          TextField(
            key: const Key('inspector-width-field'),
            controller: _wCtrl,
            decoration: const InputDecoration(
              labelText: 'Largura (m)',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<OpeningKind>(
            key: const Key('inspector-opening-kind'),
            initialValue: _openingKind,
            items: [
              for (final kind in OpeningKind.values)
                DropdownMenuItem(value: kind, child: Text(kind.wireName)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _openingKind = v);
            },
            decoration: const InputDecoration(
              labelText: 'Tipo',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('inspector-label-field'),
            controller: _textACtrl,
            decoration: const InputDecoration(
              labelText: 'Rotulo',
              isDense: true,
            ),
          ),
        ] else if (b is GondolaRunBlock) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inspector-corredor-field'),
                  controller: _textACtrl,
                  decoration: const InputDecoration(
                    labelText: 'Corredor',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('inspector-modulos-field'),
                  controller: _modulosCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Modulos',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inspector-length-field'),
                  controller: _wCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Comp. (m)',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('inspector-depth-field'),
                  controller: _hCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Prof. (m)',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<GondolaLados>(
            key: const Key('inspector-lados-dropdown'),
            initialValue: _gondolaLados,
            items: [
              for (final lado in GondolaLados.values)
                DropdownMenuItem(value: lado, child: Text(lado.wireName)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _gondolaLados = v);
            },
            decoration: const InputDecoration(
              labelText: 'Lados',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('inspector-secao-field'),
            controller: _textBCtrl,
            decoration: const InputDecoration(
              labelText: 'Secao ID',
              isDense: true,
            ),
          ),
        ] else if (b is FixtureBlock) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inspector-width-field'),
                  controller: _wCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Largura (m)',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('inspector-height-field'),
                  controller: _hCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Altura (m)',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<FixtureKind>(
            key: const Key('inspector-fixture-kind'),
            initialValue: _fixtureKind,
            items: [
              for (final kind in FixtureKind.values)
                DropdownMenuItem(value: kind, child: Text(kind.wireName)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _fixtureKind = v);
            },
            decoration: const InputDecoration(
              labelText: 'Tipo Obstaculo',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('inspector-label-field'),
            controller: _textACtrl,
            decoration: const InputDecoration(
              labelText: 'Rotulo',
              isDense: true,
            ),
          ),
        ] else if (b is SectionBlock) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inspector-width-field'),
                  controller: _wCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Largura (m)',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('inspector-height-field'),
                  controller: _hCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Altura (m)',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('inspector-nome-field'),
            controller: _textACtrl,
            decoration: const InputDecoration(
              labelText: 'Nome Secao',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('inspector-cor-field'),
            controller: _textBCtrl,
            decoration: const InputDecoration(
              labelText: 'Cor Hex',
              isDense: true,
            ),
          ),
        ] else if (b is AnchorBlock) ...[
          TextField(
            key: const Key('inspector-codigo-field'),
            controller: _textACtrl,
            decoration: const InputDecoration(
              labelText: 'Codigo Ancora',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            key: const Key('inspector-tamanho-cm-field'),
            controller: _tamanhoCmCtrl,
            decoration: const InputDecoration(
              labelText: 'Tamanho (12-15 cm)',
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<AnchorFamily>(
            key: const Key('inspector-familia-dropdown'),
            initialValue: _anchorFamilia,
            items: [
              for (final family in AnchorFamily.values)
                DropdownMenuItem(value: family, child: Text(family.wireName)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _anchorFamilia = v);
            },
            decoration: const InputDecoration(
              labelText: 'Familia AprilTag 3',
              isDense: true,
            ),
          ),
          SwitchListTile(
            key: const Key('inspector-anchor-ativa'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Ancora Ativa'),
            value: _anchorAtiva,
            onChanged: (v) => setState(() => _anchorAtiva = v),
          ),
          if (b.ativa && widget.onDeactivateAnchor != null)
            OutlinedButton(
              key: const Key('deactivate-anchor-btn'),
              onPressed: widget.onDeactivateAnchor,
              child: const Text('Desativar Ancora'),
            ),
        ],
        if (_validationError != null) ...[
          const SizedBox(height: 4),
          Text(
            _validationError!,
            style: WayfinderTypography.body(
              fontSize: 11,
              color: WayfinderTokens.statusError,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                key: const Key('inspector-apply-block-btn'),
                onPressed: _submit,
                child: const Text('Aplicar Bloco'),
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              key: const Key('delete-selected-block-btn'),
              style: OutlinedButton.styleFrom(
                foregroundColor: WayfinderTokens.statusError,
              ),
              onPressed: widget.onDelete,
              child: const Text('Remover Bloco'),
            ),
          ],
        ),
      ],
    );
  }
}

class _ParallelAislesWizardDialog extends StatefulWidget {
  const _ParallelAislesWizardDialog();

  @override
  State<_ParallelAislesWizardDialog> createState() =>
      _ParallelAislesWizardDialogState();
}

class _ParallelAislesWizardDialogState
    extends State<_ParallelAislesWizardDialog> {
  final _larguraCtrl = TextEditingController(text: '16');
  final _profCtrl = TextEditingController(text: '14');
  final _corredoresCtrl = TextEditingController(text: '3');
  final _largCorredorCtrl = TextEditingController(text: '2.0');

  @override
  void dispose() {
    _larguraCtrl.dispose();
    _profCtrl.dispose();
    _corredoresCtrl.dispose();
    _largCorredorCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Assistente de Corredores Paralelos'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('wizard-largura-field'),
                controller: _larguraCtrl,
                decoration:
                    const InputDecoration(labelText: 'Largura da Loja (m)'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('wizard-profundidade-field'),
                controller: _profCtrl,
                decoration: const InputDecoration(
                  labelText: 'Profundidade da Loja (m)',
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('wizard-corredores-count'),
                controller: _corredoresCtrl,
                decoration: const InputDecoration(
                  labelText: 'Quantidade de corredores paralelos',
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _largCorredorCtrl,
                decoration: const InputDecoration(
                  labelText: 'Largura do corredor (m)',
                ),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          key: const Key('wizard-apply-btn'),
          onPressed: () {
            Navigator.of(context).pop((
              largura: double.tryParse(_larguraCtrl.text.trim()) ?? 16,
              profundidade: double.tryParse(_profCtrl.text.trim()) ?? 14,
              corredores: int.tryParse(_corredoresCtrl.text.trim()) ?? 3,
              larguraCorredor:
                  double.tryParse(_largCorredorCtrl.text.trim()) ?? 2.0,
            ));
          },
          child: const Text('Gerar Grade Metrica'),
        ),
      ],
    );
  }
}

class _ReferenceDialogResult {
  const _ReferenceDialogResult({
    required this.file,
    required this.startInteractiveRuler,
    required this.ax,
    required this.ay,
    required this.bx,
    required this.by,
    required this.distanciaMetros,
  });

  final PickedReferenceFile file;
  final bool startInteractiveRuler;
  final double ax;
  final double ay;
  final double bx;
  final double by;
  final double distanciaMetros;
}

class _ReferenceCalibrationDialog extends StatefulWidget {
  const _ReferenceCalibrationDialog({required this.picker});

  final ReferenceFilePicker picker;

  @override
  State<_ReferenceCalibrationDialog> createState() =>
      _ReferenceCalibrationDialogState();
}

class _ReferenceCalibrationDialogState
    extends State<_ReferenceCalibrationDialog> {
  final _axCtrl = TextEditingController(text: '0');
  final _ayCtrl = TextEditingController(text: '0');
  final _bxCtrl = TextEditingController(text: '400');
  final _byCtrl = TextEditingController(text: '0');
  final _distCtrl = TextEditingController(text: '10');

  PickedReferenceFile? _pickedFile;
  bool _picking = false;

  @override
  void dispose() {
    _axCtrl.dispose();
    _ayCtrl.dispose();
    _bxCtrl.dispose();
    _byCtrl.dispose();
    _distCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectFile() async {
    setState(() => _picking = true);
    try {
      final file = await widget.picker();
      if (!mounted) return;
      if (file != null) {
        setState(() => _pickedFile = file);
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picked = _pickedFile;
    return AlertDialog(
      title: const Text('Camada de Referencia (Imagem / PDF)'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'A imagem ou PDF e restrita ao editor e calibrada por regua em 2 pontos.',
                style: WayfinderTypography.body(fontSize: 12),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                key: const Key('ref-pick-file-btn'),
                onPressed: _picking ? null : _selectFile,
                child: Text(
                  picked == null
                      ? 'Escolher Arquivo (PNG/JPEG/PDF)'
                      : '${picked.fileName} (${picked.bytes.length} bytes)',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _axCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Ponto A X (px)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _ayCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Ponto A Y (px)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _bxCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Ponto B X (px)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _byCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Ponto B Y (px)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('ref-dist-meters-field'),
                controller: _distCtrl,
                decoration: const InputDecoration(
                  labelText: 'Distancia real entre A e B (m)',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        OutlinedButton(
          key: const Key('ref-start-ruler-btn'),
          onPressed: picked == null
              ? null
              : () {
                  Navigator.of(context).pop(
                    _ReferenceDialogResult(
                      file: picked,
                      startInteractiveRuler: true,
                      ax: 0,
                      ay: 0,
                      bx: 0,
                      by: 0,
                      distanciaMetros:
                          double.tryParse(_distCtrl.text.trim()) ?? 10,
                    ),
                  );
                },
          child: const Text('Marcar 2 Pontos no Canvas'),
        ),
        ElevatedButton(
          key: const Key('ref-apply-btn'),
          onPressed: picked == null
              ? null
              : () {
                  Navigator.of(context).pop(
                    _ReferenceDialogResult(
                      file: picked,
                      startInteractiveRuler: false,
                      ax: double.tryParse(_axCtrl.text.trim()) ?? 0,
                      ay: double.tryParse(_ayCtrl.text.trim()) ?? 0,
                      bx: double.tryParse(_bxCtrl.text.trim()) ?? 400,
                      by: double.tryParse(_byCtrl.text.trim()) ?? 0,
                      distanciaMetros:
                          double.tryParse(_distCtrl.text.trim()) ?? 10,
                    ),
                  );
                },
          child: const Text('Enviar e Calibrar'),
        ),
      ],
    );
  }
}
