import 'package:flutter/foundation.dart';
import 'package:planta_core/planta_core.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../alocacoes/alocacoes_api_client.dart';
import '../alocacoes/alocacoes_models.dart';
import '../planta_editor/planta_api_client.dart';
import '../planta_editor/planta_canvas.dart';

class ModoCampoController extends ChangeNotifier {
  ModoCampoController({
    required this.loja,
    required this.plantaApiClient,
    required this.alocacoesApiClient,
    required this.sessionController,
  }) : _document = const PlantaDocument(schemaVersion: 1, blocks: []) {
    _recomputeDerived();
  }

  final LojaSummary loja;
  final PlantaApiClient plantaApiClient;
  final AlocacoesApiClient alocacoesApiClient;
  final AdminSessionController sessionController;

  PlantaDocument _document;
  ReferenciaFundoCalibracao? _referenciaFundo;
  List<GeneratedPosicao> _posicoes = const [];
  List<AnchorSuggestion> _suggestions = const [];
  List<String> _retiredAnchorCodes = const [];
  ValidationReport _validation = const ValidationReport(
    errors: [],
    warnings: [],
  );
  PlantaLayerVisibility _layers = const PlantaLayerVisibility();
  String? _selectedBlockId;
  GeneratedPosicao? _selectedPosicao;
  EanLookupOutcome? _scannedLookup;
  int _versaoPlanta = 0;
  int _versaoCatalogo = 0;
  bool _isBusy = false;
  bool _disposed = false;
  String? _errorMessage;
  String? _statusMessage;

  PlantaDocument get document => _document;
  List<GeneratedPosicao> get posicoes => _posicoes;
  List<AnchorSuggestion> get suggestions => _suggestions;
  ValidationReport get validation => _validation;
  PlantaLayerVisibility get layers => _layers;
  String? get selectedBlockId => _selectedBlockId;
  GeneratedPosicao? get selectedPosicao => _selectedPosicao;
  EanLookupOutcome? get scannedLookup => _scannedLookup;
  int get versaoPlanta => _versaoPlanta;
  int get versaoCatalogo => _versaoCatalogo;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

  PlantaBlock? get selectedBlock {
    final targetId = _selectedBlockId;
    if (targetId == null) return null;
    for (final b in _document.blocks) {
      if (b.id == targetId) return b;
    }
    return null;
  }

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

  static bool _isUnauthorizedError(Object error) {
    return (error is PlantaApiException && error.statusCode == 401) ||
        (error is AlocacoesApiException && error.statusCode == 401) ||
        (error is AdminApiException && error.statusCode == 401);
  }

  Future<void> loadAll() async {
    await _runBusy(() async {
      final results = await Future.wait([
        sessionController.runAuthenticated(
          (token) => plantaApiClient.getActivePlanta(
            accessToken: token,
            lojaId: loja.id,
          ),
          isUnauthorized: _isUnauthorizedError,
        ),
        sessionController.runAuthenticated(
          (token) => alocacoesApiClient.getLojaCatalogo(
            accessToken: token,
            lojaId: loja.id,
          ),
          isUnauthorized: _isUnauthorizedError,
        ),
      ]);
      final plantaWs = results[0] as PlantaWorkspace;
      final catWs = results[1] as LojaCatalogoWorkspace;
      if (plantaWs.planta != null) {
        _document = plantaWs.planta!.rascunho;
        _referenciaFundo = plantaWs.planta!.referenciaFundo;
        _versaoPlanta = plantaWs.planta!.versaoPlanta;
        _retiredAnchorCodes = plantaWs.retiredAnchorCodes;
        _recomputeDerived();
      }
      _versaoCatalogo = catWs.versaoCatalogo;
    });
  }

  void toggleGondolas() {
    _layers = _layers.copyWith(showGondolas: !_layers.showGondolas);
    _safeNotifyListeners();
  }

  void togglePosicoes() {
    _layers = _layers.copyWith(showPosicoes: !_layers.showPosicoes);
    _safeNotifyListeners();
  }

  void toggleAnchors() {
    _layers = _layers.copyWith(showAnchors: !_layers.showAnchors);
    _safeNotifyListeners();
  }

  void toggleSuggestions() {
    _layers = _layers.copyWith(showSuggestions: !_layers.showSuggestions);
    _safeNotifyListeners();
  }

  void selectBlock(String? blockId) {
    _selectedBlockId = blockId;
    if (blockId != null) {
      _selectedPosicao = null;
      _scannedLookup = null;
    }
    _safeNotifyListeners();
  }

  void selectPosicao(GeneratedPosicao? pos) {
    _selectedPosicao = pos;
    if (pos != null) {
      _selectedBlockId = null;
    } else {
      _scannedLookup = null;
    }
    _safeNotifyListeners();
  }

  void clearSelection() {
    _selectedBlockId = null;
    _selectedPosicao = null;
    _scannedLookup = null;
    _safeNotifyListeners();
  }

  void stepSelectedBlock(double dx, double dy) {
    final target = selectedBlock;
    if (target == null) return;

    _replaceBlock(PlantaEngine.moveBlockBy(target, dx, dy));
  }

  void rotateSelectedBlock90() {
    final target = selectedBlock;
    if (target == null) return;

    final rotated = PlantaEngine.rotateBlock90(target);
    if (rotated != null) {
      _replaceBlock(rotated);
    }
  }

  void acceptAnchorSuggestion(AnchorSuggestion suggestion) {
    final created = PlantaEngine.createAnchorFromSuggestion(
      _document,
      suggestion,
      retiredCodes: _retiredAnchorCodes.toSet(),
    );
    _document = _document.copyWith(blocks: [..._document.blocks, created]);
    _selectedBlockId = created.id;
    _selectedPosicao = null;
    _recomputeDerived();
    _statusMessage = 'Ancora ${created.codigo} adicionada pela sugestao.';
    _safeNotifyListeners();
  }

  Future<void> savePlantaDraft() async {
    await _runBusy(() async {
      final saved = await sessionController.runAuthenticated(
        (token) => plantaApiClient.saveDraft(
          accessToken: token,
          lojaId: loja.id,
          rascunho: _document,
          referenciaFundo: _referenciaFundo,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _document = saved.planta.rascunho;
      _versaoPlanta = saved.planta.versaoPlanta;
      _retiredAnchorCodes = saved.retiredAnchorCodes;
      _recomputeDerived();
      _statusMessage = 'Rascunho da Planta salvo no servidor.';
    });
  }

  Future<void> lookupScannedEan(String ean) async {
    await _runBusy(() async {
      final found = await sessionController.runAuthenticated(
        (token) => alocacoesApiClient.findProdutoByEan(
          accessToken: token,
          lojaId: loja.id,
          ean: ean,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      if (found == null) {
        _scannedLookup = null;
        _errorMessage = 'Nenhum Produto encontrado para o EAN "$ean".';
        return;
      }
      _scannedLookup = found;
      _versaoCatalogo = found.versaoCatalogo;
      _statusMessage = 'Produto "${found.produto.nome}" localizado via EAN.';
    });
  }

  Future<void> saveAlocacaoAtSelectedPosicao({
    required AlocacaoTipo tipo,
    String? dica,
  }) async {
    final pos = _selectedPosicao;
    final lookup = _scannedLookup;
    if (pos == null || lookup == null) return;

    await _runBusy(() async {
      final outcome = await sessionController.runAuthenticated(
        (token) => alocacoesApiClient.upsertAlocacao(
          accessToken: token,
          lojaId: loja.id,
          produtoId: lookup.produto.id,
          posicaoId: pos.id,
          tipo: tipo,
          dica: dica,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _versaoCatalogo = outcome.versaoCatalogo;
      final dicaSuffix =
          outcome.alocacao.dica != null ? ' (${outcome.alocacao.dica})' : '';
      _statusMessage =
          'Alocacao salva em ${outcome.alocacao.posicaoCodigo}$dicaSuffix (versao_catalogo $_versaoCatalogo).';
    });
  }

  void _replaceBlock(PlantaBlock updated) {
    final snapped = PlantaEngine.snapBlock(updated);
    _document = _document.copyWith(
      blocks: [
        for (final b in _document.blocks)
          if (b.id == snapped.id) snapped else b,
      ],
    );
    _recomputeDerived();
    _safeNotifyListeners();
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
    } on AlocacoesApiException catch (e) {
      _errorMessage = e.message;
    } on AdminApiException catch (e) {
      _errorMessage = e.message;
    } finally {
      _isBusy = false;
      _safeNotifyListeners();
    }
  }
}
