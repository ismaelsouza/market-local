import 'package:flutter/foundation.dart';
import 'package:planta_core/planta_core.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../alocacoes/alocacoes_api_client.dart';
import '../alocacoes/alocacoes_models.dart';
import '../planta_editor/planta_api_client.dart';
import '../planta_editor/planta_canvas.dart';
import '../shared/safe_change_notifier.dart';

class ModoCampoController extends ChangeNotifier
    with SafeChangeNotifier, BusyStateMixin {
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

  PlantaBlock? get selectedBlock {
    final targetId = _selectedBlockId;
    if (targetId == null) return null;
    for (final b in _document.blocks) {
      if (b.id == targetId) return b;
    }
    return null;
  }

  Future<void> loadAll() async {
    await runBusy(() async {
      final results = await Future.wait([
        sessionController.runAuthenticated(
          (token) => plantaApiClient.getActivePlanta(
            accessToken: token,
            lojaId: loja.id,
          ),
        ),
        sessionController.runAuthenticated(
          (token) => alocacoesApiClient.getLojaCatalogo(
            accessToken: token,
            lojaId: loja.id,
          ),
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
    safeNotifyListeners();
  }

  void togglePosicoes() {
    _layers = _layers.copyWith(showPosicoes: !_layers.showPosicoes);
    safeNotifyListeners();
  }

  void toggleAnchors() {
    _layers = _layers.copyWith(showAnchors: !_layers.showAnchors);
    safeNotifyListeners();
  }

  void toggleSuggestions() {
    _layers = _layers.copyWith(showSuggestions: !_layers.showSuggestions);
    safeNotifyListeners();
  }

  void selectBlock(String? blockId) {
    _selectedBlockId = blockId;
    if (blockId != null) {
      _selectedPosicao = null;
      _scannedLookup = null;
    }
    safeNotifyListeners();
  }

  void selectPosicao(GeneratedPosicao? pos) {
    _selectedPosicao = pos;
    if (pos != null) {
      _selectedBlockId = null;
    } else {
      _scannedLookup = null;
    }
    safeNotifyListeners();
  }

  void clearSelection() {
    _selectedBlockId = null;
    _selectedPosicao = null;
    _scannedLookup = null;
    safeNotifyListeners();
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
    setFeedback(status: 'Ancora ${created.codigo} adicionada pela sugestao.');
    safeNotifyListeners();
  }

  Future<void> savePlantaDraft() async {
    await runBusy(() async {
      final saved = await sessionController.runAuthenticated(
        (token) => plantaApiClient.saveDraft(
          accessToken: token,
          lojaId: loja.id,
          rascunho: _document,
          referenciaFundo: _referenciaFundo,
        ),
      );
      _document = saved.planta.rascunho;
      _versaoPlanta = saved.planta.versaoPlanta;
      _retiredAnchorCodes = saved.retiredAnchorCodes;
      _recomputeDerived();
      setFeedback(status: 'Rascunho da Planta salvo no servidor.');
    });
  }

  Future<void> lookupScannedEan(String ean) async {
    await runBusy(() async {
      final found = await sessionController.runAuthenticated(
        (token) => alocacoesApiClient.findProdutoByEan(
          accessToken: token,
          lojaId: loja.id,
          ean: ean,
        ),
      );
      if (found == null) {
        _scannedLookup = null;
        setFeedback(error: 'Nenhum Produto encontrado para o EAN "$ean".');
        return;
      }
      _scannedLookup = found;
      _versaoCatalogo = found.versaoCatalogo;
      setFeedback(status: 'Produto "${found.produto.nome}" localizado via EAN.');
    });
  }

  Future<void> saveAlocacaoAtSelectedPosicao({
    required AlocacaoTipo tipo,
    String? dica,
  }) async {
    final pos = _selectedPosicao;
    final lookup = _scannedLookup;
    if (pos == null || lookup == null) return;

    await runBusy(() async {
      final outcome = await sessionController.runAuthenticated(
        (token) => alocacoesApiClient.upsertAlocacao(
          accessToken: token,
          lojaId: loja.id,
          produtoId: lookup.produto.id,
          posicaoId: pos.id,
          tipo: tipo,
          dica: dica,
        ),
      );
      _versaoCatalogo = outcome.versaoCatalogo;
      final dicaSuffix =
          outcome.alocacao.dica != null ? ' (${outcome.alocacao.dica})' : '';
      setFeedback(
        status:
            'Alocacao salva em ${outcome.alocacao.posicaoCodigo}$dicaSuffix (versao_catalogo $_versaoCatalogo).',
      );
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
    safeNotifyListeners();
  }

  void _recomputeDerived() {
    _validation = PlantaValidator.validate(_document);
    _posicoes = PlantaEngine.generatePosicoes(_document);
    _suggestions = PlantaEngine.suggestAnchors(_document);
  }
}
