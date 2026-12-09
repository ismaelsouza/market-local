import 'package:flutter/foundation.dart';
import 'package:planta_core/planta_core.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../shared/api_http_client.dart';
import '../shared/safe_change_notifier.dart';
import 'planta_api_client.dart';
import 'reference_file_picker.dart';

class PlantaSaveOutcome {
  const PlantaSaveOutcome({
    required this.succeeded,
    this.requiresRemovalConfirmationCount,
  });

  final bool succeeded;
  final int? requiresRemovalConfirmationCount;
}

class PlantaEditorController extends ChangeNotifier
    with SafeChangeNotifier, BusyStateMixin {
  PlantaEditorController({
    required this.loja,
    required this.apiClient,
    required this.sessionController,
  }) : _document = _emptyDraftDocument() {
    _recomputeDerived();
  }

  final LojaSummary loja;
  final PlantaApiClient apiClient;
  final AdminSessionController sessionController;

  PlantaDocument _document;
  ReferenciaFundoCalibracao? _referenciaFundo;
  Uint8List? _referenceBytes;
  String? _referenceContentType;
  Uint8List? _previousReferenceBytes;
  String? _previousReferenceContentType;
  PickedReferenceFile? _pendingReferenceFile;
  MetricPoint? _rulerPointA;
  MetricPoint? _rulerPointB;
  List<PlantaVersaoSummary> _versoes = const [];
  ValidationReport _validation = const ValidationReport(
    errors: [],
    warnings: [],
  );
  List<GeneratedPosicao> _posicoes = const [];
  List<AnchorSuggestion> _suggestions = const [];
  List<String> _retiredAnchorCodes = const [];
  String? _selectedBlockId;
  int _versaoPlanta = 0;
  bool _hasPersistedPlanta = false;
  bool _isDirty = false;

  PlantaDocument get document => _document;
  ReferenciaFundoCalibracao? get referenciaFundo => _referenciaFundo;
  Uint8List? get referenceBytes => _referenceBytes;
  String? get referenceContentType => _referenceContentType;
  PickedReferenceFile? get pendingReferenceFile => _pendingReferenceFile;
  bool get isCalibratingRuler => _pendingReferenceFile != null;
  MetricPoint? get rulerPointA => _rulerPointA;
  MetricPoint? get rulerPointB => _rulerPointB;
  List<PlantaVersaoSummary> get versoes => _versoes;
  ValidationReport get validation => _validation;
  List<GeneratedPosicao> get posicoes => _posicoes;
  List<AnchorSuggestion> get suggestions => _suggestions;
  String? get selectedBlockId => _selectedBlockId;
  int get versaoPlanta => _versaoPlanta;

  PlantaBlock? get selectedBlock {
    final targetId = _selectedBlockId;
    if (targetId == null) return null;
    for (final block in _document.blocks) {
      if (block.id == targetId) return block;
    }
    return null;
  }

  static PlantaDocument _emptyDraftDocument() {
    return const PlantaDocument(
      schemaVersion: 1,
      blocks: [
        WalkableBoundaryBlock(
          id: 'wb-1',
          x: 0,
          y: 0,
          width: 14,
          height: 12,
          label: 'Salao Principal',
        ),
        OpeningBlock(
          id: 'open-main',
          x: 5,
          y: 0,
          width: 3,
          rotation: 0,
          kind: OpeningKind.entradaPrincipal,
          label: 'Entrada Principal',
        ),
      ],
    );
  }

  Future<void> loadWorkspace() async {
    await runBusy(() async {
      final workspace = await sessionController.runAuthenticated(
        (token) => apiClient.getActivePlanta(
          accessToken: token,
          lojaId: loja.id,
        ),
      );
      if (isDisposed) return;
      if (workspace.planta != null) {
        _applyWorkspaceRecord(
          workspace.planta!,
          workspace.versoes,
          retiredAnchorCodes: workspace.retiredAnchorCodes,
        );
        if (workspace.planta!.referenciaFundo != null) {
          final downloaded = await sessionController.runAuthenticated(
            (token) => apiClient.downloadReferenceBackground(
              accessToken: token,
              lojaId: loja.id,
            ),
          );
          if (isDisposed) return;
          if (downloaded != null) {
            _referenceBytes = downloaded.bytes;
            _referenceContentType = downloaded.contentType;
          }
        }
      } else {
        _versoes = workspace.versoes;
        _hasPersistedPlanta = false;
        _referenciaFundo = null;
        _referenceBytes = null;
        _referenceContentType = null;
        _recomputeDerived();
      }
    });
  }

  void selectBlock(String? blockId) {
    _selectedBlockId = blockId;
    safeNotifyListeners();
  }

  void applyParallelAislesWizard({
    required double larguraLoja,
    required double profundidadeLoja,
    required int quantidadeCorredores,
    double larguraCorredor = 2.0,
  }) {
    final generated = PlantaEngine.generateParallelAisles(
      larguraLoja: larguraLoja,
      profundidadeLoja: profundidadeLoja,
      quantidadeCorredores: quantidadeCorredores,
      larguraCorredor: larguraCorredor,
    );
    _document = _document.georreferenciamento != null
        ? generated.copyWith(georreferenciamento: _document.georreferenciamento)
        : generated;
    _selectedBlockId = _document.blocks.isNotEmpty
        ? _document.blocks.first.id
        : null;
    _isDirty = true;
    setFeedback(
      status:
          'Assistente aplicou $quantidadeCorredores corredor(es) em grade metrica.',
    );
    _recomputeDerived();
    safeNotifyListeners();
  }

  void startRulerCalibration(PickedReferenceFile file) {
    _previousReferenceBytes = _referenceBytes;
    _previousReferenceContentType = _referenceContentType;
    _pendingReferenceFile = file;
    _rulerPointA = null;
    _rulerPointB = null;
    _referenceBytes = file.bytes;
    _referenceContentType = file.contentType;
    setFeedback(
      status:
          'Clique no Ponto A e depois no Ponto B no canvas para calibrar a regua.',
    );
    safeNotifyListeners();
  }

  void recordRulerPoint(MetricPoint pxPoint) {
    if (_pendingReferenceFile == null) return;
    if (_rulerPointA == null) {
      _rulerPointA = pxPoint;
    } else if (_rulerPointB == null) {
      _rulerPointB = pxPoint;
    } else {
      _rulerPointA = pxPoint;
      _rulerPointB = null;
    }
    clearError();
    safeNotifyListeners();
  }

  void cancelRulerCalibration() {
    _pendingReferenceFile = null;
    _rulerPointA = null;
    _rulerPointB = null;
    _referenceBytes = _previousReferenceBytes;
    _referenceContentType = _previousReferenceContentType;
    _previousReferenceBytes = null;
    _previousReferenceContentType = null;
    clearStatus();
    safeNotifyListeners();
  }

  Future<bool> finishRulerCalibration(double distanciaMetros) async {
    final pending = _pendingReferenceFile;
    final pA = _rulerPointA;
    final pB = _rulerPointB;
    if (pending == null || pA == null || pB == null || distanciaMetros <= 0) {
      setError(
        'Marque dois pontos distintos (A e B) no canvas e informe uma distancia positiva em metros.',
      );
      safeNotifyListeners();
      return false;
    }

    await uploadAndCalibrateReference(
      fileName: pending.fileName,
      contentType: pending.contentType,
      bytes: pending.bytes,
      pontoAPx: pA,
      pontoBPx: pB,
      distanciaMetros: distanciaMetros,
    );

    if (errorMessage == null) {
      _pendingReferenceFile = null;
      _rulerPointA = null;
      _rulerPointB = null;
      safeNotifyListeners();
      return true;
    }
    return false;
  }

  Future<void> uploadAndCalibrateReference({
    required String fileName,
    required String contentType,
    required Uint8List bytes,
    required MetricPoint pontoAPx,
    required MetricPoint pontoBPx,
    required double distanciaMetros,
  }) async {
    await runBusy(
      () async {
        final metrosPorPixel = PlantaEngine.calibrateReferenceScale(
          pontoAPx: pontoAPx,
          pontoBPx: pontoBPx,
          distanciaMetros: distanciaMetros,
        );

        final upload = await sessionController.runAuthenticated(
          (token) => apiClient.uploadReferenceBackground(
            accessToken: token,
            lojaId: loja.id,
            fileName: fileName,
            contentType: contentType,
            bytes: bytes,
          ),
        );

        final calibrated = ReferenciaFundoCalibracao(
          storageKey: upload.storageKey,
          fileName: upload.fileName,
          contentType: upload.contentType,
          pontoAPx: pontoAPx,
          pontoBPx: pontoBPx,
          distanciaMetros: distanciaMetros,
          metrosPorPixel: metrosPorPixel,
        );

        final saved = await sessionController.runAuthenticated(
          (token) => apiClient.saveDraft(
            accessToken: token,
            lojaId: loja.id,
            rascunho: _document,
            referenciaFundo: calibrated,
          ),
        );

        _applyWorkspaceRecord(
          saved.planta,
          _versoes,
          retiredAnchorCodes: saved.retiredAnchorCodes,
        );
        _referenciaFundo = saved.planta.referenciaFundo ?? calibrated;
        _referenceBytes = bytes;
        _referenceContentType = upload.contentType;
        _previousReferenceBytes = null;
        _previousReferenceContentType = null;
        _pendingReferenceFile = null;
        _rulerPointA = null;
        _rulerPointB = null;
        setFeedback(
          status:
              'Referencia calibrada (${metrosPorPixel.toStringAsFixed(4)} m/px).',
        );
      },
      catchArgumentError: true,
    );
  }

  void addBlock(PlantaBlockType type) {
    final nextSeq = _nextBlockSequence();
    final PlantaBlock block = switch (type) {
      PlantaBlockType.walkableBoundary => WalkableBoundaryBlock(
          id: 'wb-$nextSeq',
          x: 0,
          y: 0,
          width: 12,
          height: 10,
          label: 'Area $nextSeq',
        ),
      PlantaBlockType.opening => OpeningBlock(
          id: 'open-$nextSeq',
          x: 1,
          y: 0,
          width: 2,
          rotation: 0,
          kind: OpeningKind.passagem,
          label: 'Abertura $nextSeq',
        ),
      PlantaBlockType.gondolaRun => GondolaRunBlock(
          id: 'gond-$nextSeq',
          x: 2,
          y: 2,
          length: 4,
          depth: 1,
          rotation: 0,
          corredor: 'C${nextSeq.toString().padLeft(2, '0')}',
          modulos: 3,
          lados: GondolaLados.ambos,
        ),
      PlantaBlockType.fixtureBlock => FixtureBlock(
          id: 'fix-$nextSeq',
          x: 2,
          y: 8,
          width: 1.5,
          height: 1.0,
          rotation: 0,
          kind: FixtureKind.ilha,
          label: 'Ilha $nextSeq',
        ),
      PlantaBlockType.section => SectionBlock(
          id: 'sec-$nextSeq',
          x: 2,
          y: 2,
          width: 5,
          height: 4,
          nome: 'Secao $nextSeq',
          corHex: '#E8F0FE',
        ),
      PlantaBlockType.anchor => _createReachableAnchor(nextSeq),
    };

    final snapped = PlantaEngine.snapBlock(block);
    _document = _document.copyWith(blocks: [..._document.blocks, snapped]);
    _selectedBlockId = snapped.id;
    _isDirty = true;
    clearError();
    _recomputeDerived();
    safeNotifyListeners();
  }

  int _nextBlockSequence() {
    int seq = _document.blocks.length + 1;
    final existingIds = _document.blocks.map((b) => b.id).toSet();
    while (existingIds.contains('wb-$seq') ||
        existingIds.contains('open-$seq') ||
        existingIds.contains('gond-$seq') ||
        existingIds.contains('fix-$seq') ||
        existingIds.contains('sec-$seq') ||
        existingIds.contains('anc-$seq')) {
      seq++;
    }
    return seq;
  }

  AnchorBlock _createReachableAnchor(int seq) {
    OpeningBlock? entrance;
    for (final b in _document.blocks) {
      if (b is OpeningBlock && b.kind == OpeningKind.entradaPrincipal) {
        entrance = b;
        break;
      }
    }
    final ax = entrance != null ? entrance.x + 1.0 : 1.5;
    final ay = entrance != null ? entrance.y + 1.5 : 1.5;
    return AnchorBlock(
      id: 'anc-$seq',
      codigo: PlantaEngine.nextAnchorCode(
        _document,
        retiredCodes: _retiredAnchorCodes.toSet(),
      ),
      x: ax,
      y: ay,
      rotation: 0,
      ativa: true,
      tagId: PlantaEngine.nextAnchorTagId(_document),
    );
  }

  void acceptAnchorSuggestion(AnchorSuggestion suggestion) {
    final snapped = PlantaEngine.createAnchorFromSuggestion(
      _document,
      suggestion,
      retiredCodes: _retiredAnchorCodes.toSet(),
    );
    _document = _document.copyWith(blocks: [..._document.blocks, snapped]);
    _selectedBlockId = snapped.id;
    _isDirty = true;
    setFeedback(status: 'Ancora ${snapped.codigo} adicionada.');
    _recomputeDerived();
    safeNotifyListeners();
  }

  Future<void> deactivateSelectedAnchor() async {
    final target = selectedBlock;
    if (target is! AnchorBlock) return;
    await runBusy(() async {
      if (!_hasPersistedPlanta || _isDirty) {
        final saved = await sessionController.runAuthenticated(
          (token) => apiClient.saveDraft(
            accessToken: token,
            lojaId: loja.id,
            rascunho: _document,
            referenciaFundo: _referenciaFundo,
          ),
        );
        _applyWorkspaceRecord(
          saved.planta,
          _versoes,
          retiredAnchorCodes: saved.retiredAnchorCodes,
        );
      }

      final result = await sessionController.runAuthenticated(
        (token) => apiClient.deactivateAnchor(
          accessToken: token,
          lojaId: loja.id,
          anchorId: target.id,
        ),
      );
      _applyWorkspaceRecord(
        result.planta,
        _versoes,
        retiredAnchorCodes: result.retiredAnchorCodes,
      );
      setFeedback(
        status:
            'Ancora ${target.codigo} desativada (codigo reservado permanentemente).',
      );
    });
  }

  Future<DownloadedFile?> fetchAnchorsPdf({
    List<String>? anchorIds,
  }) async {
    DownloadedFile? file;
    await runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadAnchorsPdf(
          accessToken: token,
          lojaId: loja.id,
          anchorIds: anchorIds,
        ),
      );
      setFeedback(status: 'PDF de Ancoras A4 pronto.');
    });
    return file;
  }

  Future<DownloadedFile?> fetchEntryPosterPdf() async {
    DownloadedFile? file;
    await runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadEntryPosterPdf(
          accessToken: token,
          lojaId: loja.id,
        ),
      );
      setFeedback(status: 'Cartaz QR de entrada A4 pronto.');
    });
    return file;
  }

  void moveBlock(String blockId, double newX, double newY) {
    PlantaBlock? target;
    for (final b in _document.blocks) {
      if (b.id == blockId) {
        target = b;
        break;
      }
    }
    if (target == null) return;

    updateBlock(PlantaEngine.moveBlockTo(target, newX, newY));
  }

  void rotateSelectedBlock90() {
    final target = selectedBlock;
    if (target == null) return;

    final rotated = PlantaEngine.rotateBlock90(target);
    if (rotated == null) return;

    updateBlock(rotated);
  }

  void updateBlock(PlantaBlock updated) {
    final snapped = PlantaEngine.snapBlock(updated);
    _document = _document.copyWith(
      blocks: [
        for (final b in _document.blocks)
          if (b.id == snapped.id) snapped else b,
      ],
    );
    _isDirty = true;
    clearError();
    _recomputeDerived();
    safeNotifyListeners();
  }

  void removeBlock(String blockId) {
    _document = _document.copyWith(
      blocks: _document.blocks.where((b) => b.id != blockId).toList(),
    );
    if (_selectedBlockId == blockId) {
      _selectedBlockId = null;
    }
    _isDirty = true;
    clearError();
    _recomputeDerived();
    safeNotifyListeners();
  }

  void updateGeorreferenciamento(GeorreferenciamentoAfim? georef) {
    _document = georef == null
        ? _document.copyWith(clearGeorreferenciamento: true)
        : _document.copyWith(georreferenciamento: georef);
    _isDirty = true;
    clearError();
    _recomputeDerived();
    safeNotifyListeners();
  }

  Future<int?> previewPosicaoRemovalImpact(List<String> posicaoIds) async {
    int? count;
    await runBusy(() async {
      final impact = await sessionController.runAuthenticated(
        (token) => apiClient.checkPosicoesImpact(
          accessToken: token,
          lojaId: loja.id,
          posicaoIds: posicaoIds,
        ),
      );
      count = impact.impactedProdutosCount;
    });
    return count;
  }

  Future<bool> confirmAndRemovePosicoes({
    required String gondolaId,
    required List<String> posicaoIds,
  }) async {
    final previousDoc = _document;
    final previousDirty = _isDirty;
    final updatedBlocks = [
      for (final block in _document.blocks)
        if (block is GondolaRunBlock && block.id == gondolaId)
          block.copyWith(
            removedPosicaoIds: {...block.removedPosicaoIds, ...posicaoIds},
          )
        else
          block,
    ];
    _document = _document.copyWith(blocks: updatedBlocks);
    _recomputeDerived();
    final outcome = await saveDraft(confirmarRemocaoPosicoes: true);
    if (!outcome.succeeded) {
      _document = previousDoc;
      _isDirty = previousDirty;
      _recomputeDerived();
      safeNotifyListeners();
      return false;
    }
    return true;
  }

  Future<PlantaSaveOutcome> _saveDraftInternal({
    required bool confirmarRemocaoPosicoes,
  }) async {
    try {
      final saved = await sessionController.runAuthenticated(
        (token) => apiClient.saveDraft(
          accessToken: token,
          lojaId: loja.id,
          rascunho: _document,
          referenciaFundo: _referenciaFundo,
          confirmarRemocaoPosicoes: confirmarRemocaoPosicoes,
        ),
      );
      _applyWorkspaceRecord(
        saved.planta,
        _versoes,
        retiredAnchorCodes: saved.retiredAnchorCodes,
      );
      return const PlantaSaveOutcome(succeeded: true);
    } on ApiException catch (e) {
      if (e.statusCode == 409 &&
          e.code == 'POSICAO_REMOVAL_CONFIRMATION_REQUIRED') {
        return PlantaSaveOutcome(
          succeeded: false,
          requiresRemovalConfirmationCount: e.impactedProdutosCount ?? 0,
        );
      }
      rethrow;
    }
  }

  Future<PlantaSaveOutcome> saveDraft({
    bool confirmarRemocaoPosicoes = false,
  }) async {
    PlantaSaveOutcome outcome = const PlantaSaveOutcome(succeeded: false);
    await runBusy(() async {
      outcome = await _saveDraftInternal(
        confirmarRemocaoPosicoes: confirmarRemocaoPosicoes,
      );
      if (outcome.succeeded) {
        setFeedback(status: 'Rascunho da Planta salvo.');
      }
    });
    return outcome;
  }

  Future<PlantaSaveOutcome> publish({
    bool confirmarRemocaoPosicoes = false,
  }) async {
    if (!_validation.canPublish) {
      setError('Corrija os bloqueios topologicos antes de publicar.');
      safeNotifyListeners();
      return const PlantaSaveOutcome(succeeded: false);
    }

    PlantaSaveOutcome outcome = const PlantaSaveOutcome(succeeded: false);
    await runBusy(() async {
      if (_isDirty || !_hasPersistedPlanta) {
        final draftOutcome = await _saveDraftInternal(
          confirmarRemocaoPosicoes: confirmarRemocaoPosicoes,
        );
        if (!draftOutcome.succeeded) {
          outcome = draftOutcome;
          return;
        }
      }

      final workspace = await sessionController.runAuthenticated(
        (token) => apiClient.publishPlanta(
          accessToken: token,
          lojaId: loja.id,
        ),
      );
      if (workspace.planta != null) {
        _applyWorkspaceRecord(
          workspace.planta!,
          workspace.versoes,
          retiredAnchorCodes: workspace.retiredAnchorCodes,
        );
        setFeedback(
          status:
              'Planta publicada na versao_planta ${workspace.planta!.versaoPlanta}.',
        );
      }
      outcome = const PlantaSaveOutcome(succeeded: true);
    });
    return outcome;
  }

  Future<void> rollbackTo(int versao) async {
    await runBusy(() async {
      final workspace = await sessionController.runAuthenticated(
        (token) => apiClient.rollbackToVersion(
          accessToken: token,
          lojaId: loja.id,
          versao: versao,
        ),
      );
      if (workspace.planta != null) {
        _applyWorkspaceRecord(
          workspace.planta!,
          workspace.versoes,
          retiredAnchorCodes: workspace.retiredAnchorCodes,
        );
        setFeedback(
          status:
              'Rollback para versao $versao concluido (versao_planta ${workspace.planta!.versaoPlanta}).',
        );
      }
    });
  }

  void _applyWorkspaceRecord(
    PlantaRecord record,
    List<PlantaVersaoSummary> versoes, {
    List<String>? retiredAnchorCodes,
  }) {
    _document = record.rascunho;
    _referenciaFundo = record.referenciaFundo;
    if (record.referenciaFundo == null) {
      _referenceBytes = null;
      _referenceContentType = null;
    }
    _versaoPlanta = record.versaoPlanta;
    _versoes = versoes;
    if (retiredAnchorCodes != null) {
      _retiredAnchorCodes = retiredAnchorCodes;
    }
    _hasPersistedPlanta = true;
    _isDirty = false;
    _recomputeDerived();
  }

  void _recomputeDerived() {
    _validation = PlantaValidator.validate(_document);
    _posicoes = PlantaEngine.generatePosicoes(_document);
    _suggestions = PlantaEngine.suggestAnchors(_document);
  }
}
