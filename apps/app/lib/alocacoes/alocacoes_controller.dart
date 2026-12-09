import 'package:flutter/foundation.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import '../shared/api_http_client.dart';
import '../shared/safe_change_notifier.dart';
import 'alocacoes_api_client.dart';
import 'alocacoes_models.dart';

class AlocacoesController extends ChangeNotifier
    with SafeChangeNotifier, BusyStateMixin {
  AlocacoesController({
    required this.loja,
    required this.apiClient,
    required this.sessionController,
    String? initialProdutoId,
  }) : _selectedProdutoId = initialProdutoId;

  final LojaSummary loja;
  final AlocacoesApiClient apiClient;
  final AdminSessionController sessionController;

  int _versaoCatalogo = 0;
  int _versaoPlanta = 0;
  List<PosicaoResumo> _posicoes = const [];
  List<LojaProdutoCatalogo> _produtos = const [];
  List<CatalogoVersaoSummary> _versoes = const [];
  String? _selectedProdutoId;
  String _searchQuery = '';
  AlocacaoCsvPreviewResult? _csvPreview;
  String _pendingCsvContent = '';

  int get versaoCatalogo => _versaoCatalogo;
  int get versaoPlanta => _versaoPlanta;
  List<PosicaoResumo> get posicoes => _posicoes;
  List<LojaProdutoCatalogo> get produtos => _produtos;
  List<CatalogoVersaoSummary> get versoes => _versoes;
  AlocacaoCsvPreviewResult? get csvPreview => _csvPreview;

  LojaProdutoCatalogo? get selectedProduto {
    if (_produtos.isEmpty) return null;
    if (_selectedProdutoId != null) {
      for (final p in _produtos) {
        if (p.id == _selectedProdutoId) return p;
      }
    }
    return _produtos.first;
  }

  bool get canConfirmCsv =>
      !isBusy &&
      _csvPreview != null &&
      _csvPreview!.errorCount == 0 &&
      _csvPreview!.validCount > 0 &&
      _pendingCsvContent.trim().isNotEmpty;

  void _applyWorkspace(LojaCatalogoWorkspace ws) {
    _versaoCatalogo = ws.versaoCatalogo;
    _versaoPlanta = ws.versaoPlanta;
    _posicoes = ws.posicoes;
    _produtos = ws.produtos;
    _versoes = ws.versoes;
    if (_selectedProdutoId == null && _produtos.isNotEmpty) {
      _selectedProdutoId = _produtos.first.id;
    }
  }

  Future<void> loadWorkspace({String? query}) async {
    if (query != null) {
      _searchQuery = query;
    }
    await runBusy(() async {
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
      );
      _applyWorkspace(ws);
    });
  }

  void selectProduto(LojaProdutoCatalogo produto) {
    _selectedProdutoId = produto.id;
    clearError();
    safeNotifyListeners();
  }

  Future<void> toggleDisponibilidade(String produtoId, bool disponivel) async {
    await runBusy(() async {
      final res = await sessionController.runAuthenticated(
        (token) => apiClient.setDisponibilidade(
          accessToken: token,
          lojaId: loja.id,
          produtoId: produtoId,
          disponivel: disponivel,
        ),
      );
      _versaoCatalogo = res.versaoCatalogo;
      _versaoPlanta = res.versaoPlanta;
      _versoes = res.versoes;
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
      );
      _applyWorkspace(ws);
      setFeedback(
        status:
            'Disponibilidade atualizada na versao_catalogo $_versaoCatalogo.',
      );
    });
  }

  Future<void> saveAlocacao({
    required String produtoId,
    required String posicaoId,
    required AlocacaoTipo tipo,
    String? dica,
  }) async {
    await runBusy(() async {
      final res = await sessionController.runAuthenticated(
        (token) => apiClient.upsertAlocacao(
          accessToken: token,
          lojaId: loja.id,
          produtoId: produtoId,
          posicaoId: posicaoId,
          tipo: tipo,
          dica: dica,
        ),
      );
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
      );
      _applyWorkspace(ws);
      setFeedback(
        status:
            'Alocacao salva em ${res.alocacao.posicaoCodigo} (versao_catalogo $_versaoCatalogo).',
      );
    });
  }

  Future<void> deleteAlocacao(String alocacaoId) async {
    await runBusy(() async {
      await sessionController.runAuthenticated(
        (token) => apiClient.deleteAlocacao(
          accessToken: token,
          lojaId: loja.id,
          alocacaoId: alocacaoId,
        ),
      );
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
      );
      _applyWorkspace(ws);
      setFeedback(
        status: 'Alocacao removida (versao_catalogo $_versaoCatalogo).',
      );
    });
  }

  Future<DownloadedFile?> fetchCsvTemplate() async {
    DownloadedFile? file;
    await runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadCsvTemplate(
          accessToken: token,
          lojaId: loja.id,
        ),
      );
      setFeedback(status: 'Planilha CSV modelo de Alocacoes pronta.');
    });
    return file;
  }

  void setPendingCsv({
    required String content,
    String? fileName,
  }) {
    _pendingCsvContent = content;
    _csvPreview = null;
    clearError();
    safeNotifyListeners();
  }

  Future<void> previewCsv() async {
    if (_pendingCsvContent.trim().isEmpty) {
      setError('Selecione ou cole um arquivo CSV antes de validar.');
      safeNotifyListeners();
      return;
    }
    await runBusy(() async {
      _csvPreview = await sessionController.runAuthenticated(
        (token) => apiClient.previewCsv(
          accessToken: token,
          lojaId: loja.id,
          csvContent: _pendingCsvContent,
        ),
      );
      if (_csvPreview!.errorCount > 0) {
        setFeedback(
          error: 'Pre-visualizacao encontrou ${_csvPreview!.errorCount} erro(s).',
        );
      } else {
        setFeedback(
          status:
              'Pre-visualizacao pronta: ${_csvPreview!.validCount} linha(s) validas.',
        );
      }
    });
  }

  Future<void> confirmCsv() async {
    if (!canConfirmCsv) return;
    await runBusy(() async {
      final res = await sessionController.runAuthenticated(
        (token) => apiClient.confirmCsv(
          accessToken: token,
          lojaId: loja.id,
          csvContent: _pendingCsvContent,
        ),
      );
      _csvPreview = null;
      _pendingCsvContent = '';
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
      );
      _applyWorkspace(ws);
      setFeedback(
        status:
            'CSV confirmado (${res.importedCount} linha(s), versao_catalogo $_versaoCatalogo).',
      );
    });
  }

  Future<void> rollbackTo(int versao) async {
    await runBusy(() async {
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.rollbackCatalogo(
          accessToken: token,
          lojaId: loja.id,
          versao: versao,
        ),
      );
      _applyWorkspace(ws);
      setFeedback(
        status:
            'Rollback do catalogo para v$versao concluido (versao_catalogo $_versaoCatalogo).',
      );
    });
  }
}
