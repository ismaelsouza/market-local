import 'package:flutter/foundation.dart';
import 'package:planta_core/planta_core.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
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

class PlantaEditorController extends ChangeNotifier {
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
  bool _isBusy = false;
  bool _disposed = false;
  String? _errorMessage;
  String? _statusMessage;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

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
  List<String> get retiredAnchorCodes => _retiredAnchorCodes;
  String? get selectedBlockId => _selectedBlockId;
  int get versaoPlanta => _versaoPlanta;
  bool get isDirty => _isDirty;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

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

  static bool _isUnauthorizedError(Object error) {
    return (error is PlantaApiException && error.statusCode == 401) ||
        (error is AdminApiException && error.statusCode == 401);
  }

  Future<void> loadWorkspace() async {
    await _runBusy(() async {
      final workspace = await sessionController.runAuthenticated(
        (token) => apiClient.getActivePlanta(
          accessToken: token,
          lojaId: loja.id,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      if (_disposed) return;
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
            isUnauthorized: _isUnauthorizedError,
          );
          if (_disposed) return;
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
    _safeNotifyListeners();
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
    _errorMessage = null;
    _statusMessage =
        'Assistente aplicou $quantidadeCorredores corredor(es) em grade metrica.';
    _recomputeDerived();
    _safeNotifyListeners();
  }

  void startRulerCalibration(PickedReferenceFile file) {
    _previousReferenceBytes = _referenceBytes;
    _previousReferenceContentType = _referenceContentType;
    _pendingReferenceFile = file;
    _rulerPointA = null;
    _rulerPointB = null;
    _referenceBytes = file.bytes;
    _referenceContentType = file.contentType;
    _errorMessage = null;
    _statusMessage =
        'Clique no Ponto A e depois no Ponto B no canvas para calibrar a regua.';
    _safeNotifyListeners();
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
    _errorMessage = null;
    _safeNotifyListeners();
  }

  void cancelRulerCalibration() {
    _pendingReferenceFile = null;
    _rulerPointA = null;
    _rulerPointB = null;
    _referenceBytes = _previousReferenceBytes;
    _referenceContentType = _previousReferenceContentType;
    _previousReferenceBytes = null;
    _previousReferenceContentType = null;
    _statusMessage = null;
    _safeNotifyListeners();
  }

  Future<bool> finishRulerCalibration(double distanciaMetros) async {
    final pending = _pendingReferenceFile;
    final pA = _rulerPointA;
    final pB = _rulerPointB;
    if (pending == null || pA == null || pB == null || distanciaMetros <= 0) {
      _errorMessage =
          'Marque dois pontos distintos (A e B) no canvas e informe uma distancia positiva em metros.';
      _safeNotifyListeners();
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

    if (_errorMessage == null) {
      _pendingReferenceFile = null;
      _rulerPointA = null;
      _rulerPointB = null;
      _safeNotifyListeners();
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
    await _runBusy(() async {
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
        isUnauthorized: _isUnauthorizedError,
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
        isUnauthorized: _isUnauthorizedError,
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
      _statusMessage =
          'Referencia calibrada (${metrosPorPixel.toStringAsFixed(4)} m/px).';
    });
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
    _errorMessage = null;
    _recomputeDerived();
    _safeNotifyListeners();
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
      codigo: _nextAnchorCode(),
      x: ax,
      y: ay,
      rotation: 0,
      ativa: true,
      tagId: _nextAnchorTagId(),
    );
  }

  String _nextAnchorCode() {
    final used = <String>{
      ..._retiredAnchorCodes,
      for (final b in _document.blocks.whereType<AnchorBlock>()) b.codigo,
    };
    int idx = 1;
    while (used.contains('ANC-${idx.toString().padLeft(2, '0')}')) {
      idx++;
    }
    return 'ANC-${idx.toString().padLeft(2, '0')}';
  }

  int _nextAnchorTagId() {
    final used = <int>{
      for (final b in _document.blocks.whereType<AnchorBlock>())
        if (b.tagId != null) b.tagId!,
    };
    int tagId = 1;
    while (used.contains(tagId)) {
      tagId++;
    }
    return tagId;
  }

  void acceptAnchorSuggestion(AnchorSuggestion suggestion) {
    final seq = _nextBlockSequence();
    final block = AnchorBlock(
      id: 'anc-$seq',
      codigo: _nextAnchorCode(),
      x: suggestion.x,
      y: suggestion.y,
      rotation: suggestion.rotation,
      ativa: true,
      tamanhoCm: 14.0,
      familia: AnchorFamily.tagStandard41h12,
      tagId: _nextAnchorTagId(),
    );
    final snapped = PlantaEngine.snapBlock(block);
    _document = _document.copyWith(blocks: [..._document.blocks, snapped]);
    _selectedBlockId = snapped.id;
    _isDirty = true;
    _errorMessage = null;
    _statusMessage = 'Ancora ${(snapped as AnchorBlock).codigo} adicionada.';
    _recomputeDerived();
    _safeNotifyListeners();
  }

  Future<void> deactivateSelectedAnchor() async {
    final target = selectedBlock;
    if (target is! AnchorBlock) return;
    await _runBusy(() async {
      if (!_hasPersistedPlanta || _isDirty) {
        final saved = await sessionController.runAuthenticated(
          (token) => apiClient.saveDraft(
            accessToken: token,
            lojaId: loja.id,
            rascunho: _document,
            referenciaFundo: _referenciaFundo,
          ),
          isUnauthorized: _isUnauthorizedError,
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
        isUnauthorized: _isUnauthorizedError,
      );
      _applyWorkspaceRecord(
        result.planta,
        _versoes,
        retiredAnchorCodes: result.retiredAnchorCodes,
      );
      _statusMessage =
          'Ancora ${target.codigo} desativada (codigo reservado permanentemente).';
    });
  }

  Future<DownloadedReferenceFile?> fetchAnchorsPdf({
    List<String>? anchorIds,
  }) async {
    DownloadedReferenceFile? file;
    await _runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadAnchorsPdf(
          accessToken: token,
          lojaId: loja.id,
          anchorIds: anchorIds,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _statusMessage = 'PDF de Ancoras A4 pronto.';
    });
    return file;
  }

  Future<DownloadedReferenceFile?> fetchEntryPosterPdf() async {
    DownloadedReferenceFile? file;
    await _runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadEntryPosterPdf(
          accessToken: token,
          lojaId: loja.id,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _statusMessage = 'Cartaz QR de entrada A4 pronto.';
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

    final PlantaBlock moved = switch (target) {
      final WalkableBoundaryBlock b => b.copyWith(x: newX, y: newY),
      final OpeningBlock b => b.copyWith(x: newX, y: newY),
      final GondolaRunBlock b => b.copyWith(x: newX, y: newY),
      final FixtureBlock b => b.copyWith(x: newX, y: newY),
      final SectionBlock b => b.copyWith(x: newX, y: newY),
      final AnchorBlock b => b.copyWith(x: newX, y: newY),
    };
    updateBlock(moved);
  }

  void rotateSelectedBlock90() {
    final target = selectedBlock;
    if (target == null) return;

    final PlantaBlock? rotated = switch (target) {
      final OpeningBlock b => b.copyWith(
          rotation: PlantaEngine.normalizeOrthogonalAngle(b.rotation + 90),
        ),
      final GondolaRunBlock b => b.copyWith(
          rotation: PlantaEngine.normalizeOrthogonalAngle(b.rotation + 90),
        ),
      final FixtureBlock b => b.copyWith(
          rotation: PlantaEngine.normalizeOrthogonalAngle(b.rotation + 90),
        ),
      final AnchorBlock b => b.copyWith(
          rotation: PlantaEngine.normalizeOrthogonalAngle(b.rotation + 90),
        ),
      WalkableBoundaryBlock() || SectionBlock() => null,
    };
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
    _errorMessage = null;
    _recomputeDerived();
    _safeNotifyListeners();
  }

  void removeBlock(String blockId) {
    _document = _document.copyWith(
      blocks: _document.blocks.where((b) => b.id != blockId).toList(),
    );
    if (_selectedBlockId == blockId) {
      _selectedBlockId = null;
    }
    _isDirty = true;
    _errorMessage = null;
    _recomputeDerived();
    _safeNotifyListeners();
  }

  void updateGeorreferenciamento(GeorreferenciamentoAfim? georef) {
    _document = georef == null
        ? _document.copyWith(clearGeorreferenciamento: true)
        : _document.copyWith(georreferenciamento: georef);
    _isDirty = true;
    _errorMessage = null;
    _recomputeDerived();
    _safeNotifyListeners();
  }

  Future<int?> previewPosicaoRemovalImpact(List<String> posicaoIds) async {
    int? count;
    await _runBusy(() async {
      final impact = await sessionController.runAuthenticated(
        (token) => apiClient.checkPosicoesImpact(
          accessToken: token,
          lojaId: loja.id,
          posicaoIds: posicaoIds,
        ),
        isUnauthorized: _isUnauthorizedError,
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
      _safeNotifyListeners();
      return false;
    }
    return true;
  }

  Future<PlantaSaveOutcome> saveDraft({
    bool confirmarRemocaoPosicoes = false,
  }) async {
    PlantaSaveOutcome outcome = const PlantaSaveOutcome(succeeded: false);
    await _runBusy(() async {
      try {
        final saved = await sessionController.runAuthenticated(
          (token) => apiClient.saveDraft(
            accessToken: token,
            lojaId: loja.id,
            rascunho: _document,
            referenciaFundo: _referenciaFundo,
            confirmarRemocaoPosicoes: confirmarRemocaoPosicoes,
          ),
          isUnauthorized: _isUnauthorizedError,
        );
        _applyWorkspaceRecord(
          saved.planta,
          _versoes,
          retiredAnchorCodes: saved.retiredAnchorCodes,
        );
        _statusMessage = 'Rascunho da Planta salvo.';
        outcome = const PlantaSaveOutcome(succeeded: true);
      } on PlantaApiException catch (e) {
        if (e.statusCode == 409 &&
            e.code == 'POSICAO_REMOVAL_CONFIRMATION_REQUIRED') {
          outcome = PlantaSaveOutcome(
            succeeded: false,
            requiresRemovalConfirmationCount: e.impactedProdutosCount ?? 0,
          );
          return;
        }
        rethrow;
      }
    });
    return outcome;
  }

  Future<PlantaSaveOutcome> publish({
    bool confirmarRemocaoPosicoes = false,
  }) async {
    if (!_validation.canPublish) {
      _errorMessage = 'Corrija os bloqueios topologicos antes de publicar.';
      _safeNotifyListeners();
      return const PlantaSaveOutcome(succeeded: false);
    }

    PlantaSaveOutcome outcome = const PlantaSaveOutcome(succeeded: false);
    await _runBusy(() async {
      if (_isDirty || !_hasPersistedPlanta) {
        try {
          final saved = await sessionController.runAuthenticated(
            (token) => apiClient.saveDraft(
              accessToken: token,
              lojaId: loja.id,
              rascunho: _document,
              referenciaFundo: _referenciaFundo,
              confirmarRemocaoPosicoes: confirmarRemocaoPosicoes,
            ),
            isUnauthorized: _isUnauthorizedError,
          );
          _applyWorkspaceRecord(
            saved.planta,
            _versoes,
            retiredAnchorCodes: saved.retiredAnchorCodes,
          );
        } on PlantaApiException catch (e) {
          if (e.statusCode == 409 &&
              e.code == 'POSICAO_REMOVAL_CONFIRMATION_REQUIRED') {
            outcome = PlantaSaveOutcome(
              succeeded: false,
              requiresRemovalConfirmationCount: e.impactedProdutosCount ?? 0,
            );
            return;
          }
          rethrow;
        }
      }

      final workspace = await sessionController.runAuthenticated(
        (token) => apiClient.publishPlanta(
          accessToken: token,
          lojaId: loja.id,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      if (workspace.planta != null) {
        _applyWorkspaceRecord(
          workspace.planta!,
          workspace.versoes,
          retiredAnchorCodes: workspace.retiredAnchorCodes,
        );
        _statusMessage =
            'Planta publicada na versao_planta ${workspace.planta!.versaoPlanta}.';
      }
      outcome = const PlantaSaveOutcome(succeeded: true);
    });
    return outcome;
  }

  Future<void> rollbackTo(int versao) async {
    await _runBusy(() async {
      final workspace = await sessionController.runAuthenticated(
        (token) => apiClient.rollbackToVersion(
          accessToken: token,
          lojaId: loja.id,
          versao: versao,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      if (workspace.planta != null) {
        _applyWorkspaceRecord(
          workspace.planta!,
          workspace.versoes,
          retiredAnchorCodes: workspace.retiredAnchorCodes,
        );
        _statusMessage =
            'Rollback para versao $versao concluido (versao_planta ${workspace.planta!.versaoPlanta}).';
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

  Future<void> _runBusy(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    _safeNotifyListeners();
    try {
      await action();
    } on PlantaApiException catch (e) {
      _errorMessage = e.message;
    } on AdminApiException catch (e) {
      _errorMessage = e.message;
    } on ArgumentError catch (e) {
      _errorMessage = '${e.message}';
    } finally {
      _isBusy = false;
      _safeNotifyListeners();
    }
  }
}
