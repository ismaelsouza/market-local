import 'package:flutter/foundation.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import 'alocacoes_api_client.dart';
import 'alocacoes_models.dart';

class AlocacoesController extends ChangeNotifier {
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
  String? _pendingCsvFileName;
  bool _isBusy = false;
  bool _disposed = false;
  String? _errorMessage;
  String? _statusMessage;

  int get versaoCatalogo => _versaoCatalogo;
  int get versaoPlanta => _versaoPlanta;
  List<PosicaoResumo> get posicoes => _posicoes;
  List<LojaProdutoCatalogo> get produtos => _produtos;
  List<CatalogoVersaoSummary> get versoes => _versoes;
  String get searchQuery => _searchQuery;
  AlocacaoCsvPreviewResult? get csvPreview => _csvPreview;
  String get pendingCsvContent => _pendingCsvContent;
  String? get pendingCsvFileName => _pendingCsvFileName;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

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
      !_isBusy &&
      _csvPreview != null &&
      _csvPreview!.errorCount == 0 &&
      _csvPreview!.validCount > 0 &&
      _pendingCsvContent.trim().isNotEmpty;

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
    return (error is AlocacoesApiException && error.statusCode == 401) ||
        (error is AdminApiException && error.statusCode == 401);
  }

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
    await _runBusy(() async {
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _applyWorkspace(ws);
    });
  }

  void selectProduto(LojaProdutoCatalogo produto) {
    _selectedProdutoId = produto.id;
    _errorMessage = null;
    _safeNotifyListeners();
  }

  Future<void> toggleDisponibilidade(String produtoId, bool disponivel) async {
    await _runBusy(() async {
      final res = await sessionController.runAuthenticated(
        (token) => apiClient.setDisponibilidade(
          accessToken: token,
          lojaId: loja.id,
          produtoId: produtoId,
          disponivel: disponivel,
        ),
        isUnauthorized: _isUnauthorizedError,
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
        isUnauthorized: _isUnauthorizedError,
      );
      _applyWorkspace(ws);
      _statusMessage = 'Disponibilidade atualizada na versao_catalogo $_versaoCatalogo.';
    });
  }

  Future<void> saveAlocacao({
    required String produtoId,
    required String posicaoId,
    required AlocacaoTipo tipo,
    String? dica,
  }) async {
    await _runBusy(() async {
      final res = await sessionController.runAuthenticated(
        (token) => apiClient.upsertAlocacao(
          accessToken: token,
          lojaId: loja.id,
          produtoId: produtoId,
          posicaoId: posicaoId,
          tipo: tipo,
          dica: dica,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _applyWorkspace(ws);
      _statusMessage =
          'Alocacao salva em ${res.alocacao.posicaoCodigo} (versao_catalogo $_versaoCatalogo).';
    });
  }

  Future<void> deleteAlocacao(String alocacaoId) async {
    await _runBusy(() async {
      await sessionController.runAuthenticated(
        (token) => apiClient.deleteAlocacao(
          accessToken: token,
          lojaId: loja.id,
          alocacaoId: alocacaoId,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _applyWorkspace(ws);
      _statusMessage = 'Alocacao removida (versao_catalogo $_versaoCatalogo).';
    });
  }

  Future<AlocacaoDownloadedFile?> fetchCsvTemplate() async {
    AlocacaoDownloadedFile? file;
    await _runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadCsvTemplate(
          accessToken: token,
          lojaId: loja.id,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _statusMessage = 'Planilha CSV modelo de Alocacoes pronta.';
    });
    return file;
  }

  void setPendingCsv({
    required String content,
    String? fileName,
  }) {
    _pendingCsvContent = content;
    _pendingCsvFileName = fileName;
    _csvPreview = null;
    _errorMessage = null;
    _safeNotifyListeners();
  }

  Future<void> previewCsv() async {
    if (_pendingCsvContent.trim().isEmpty) {
      _errorMessage = 'Selecione ou cole um arquivo CSV antes de validar.';
      _safeNotifyListeners();
      return;
    }
    await _runBusy(() async {
      _csvPreview = await sessionController.runAuthenticated(
        (token) => apiClient.previewCsv(
          accessToken: token,
          lojaId: loja.id,
          csvContent: _pendingCsvContent,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      if (_csvPreview!.errorCount > 0) {
        _errorMessage =
            'Pre-visualizacao encontrou ${_csvPreview!.errorCount} erro(s).';
      } else {
        _statusMessage =
            'Pre-visualizacao pronta: ${_csvPreview!.validCount} linha(s) validas.';
      }
    });
  }

  Future<void> confirmCsv() async {
    if (!canConfirmCsv) return;
    await _runBusy(() async {
      final res = await sessionController.runAuthenticated(
        (token) => apiClient.confirmCsv(
          accessToken: token,
          lojaId: loja.id,
          csvContent: _pendingCsvContent,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _csvPreview = null;
      _pendingCsvContent = '';
      _pendingCsvFileName = null;
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.getLojaCatalogo(
          accessToken: token,
          lojaId: loja.id,
          query: _searchQuery,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _applyWorkspace(ws);
      _statusMessage =
          'CSV confirmado (${res.importedCount} linha(s), versao_catalogo $_versaoCatalogo).';
    });
  }

  Future<void> rollbackTo(int versao) async {
    await _runBusy(() async {
      final ws = await sessionController.runAuthenticated(
        (token) => apiClient.rollbackCatalogo(
          accessToken: token,
          lojaId: loja.id,
          versao: versao,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _applyWorkspace(ws);
      _statusMessage =
          'Rollback do catalogo para v$versao concluido (versao_catalogo $_versaoCatalogo).';
    });
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    _safeNotifyListeners();
    try {
      await action();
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
