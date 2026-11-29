import 'package:flutter/foundation.dart';

import '../admin/admin_models.dart';
import '../admin/admin_session_controller.dart';
import 'catalogo_api_client.dart';
import 'catalogo_models.dart';

class CatalogoController extends ChangeNotifier {
  CatalogoController({
    required this.apiClient,
    required this.sessionController,
  });

  final CatalogoApiClient apiClient;
  final AdminSessionController sessionController;

  List<ProdutoCatalogo> _produtos = const [];
  ProdutoCatalogo? _selectedProduto;
  String _searchQuery = '';
  CsvPreviewResult? _csvPreview;
  String _pendingCsvContent = '';
  String? _pendingCsvFileName;
  bool _isBusy = false;
  bool _disposed = false;
  String? _errorMessage;
  String? _statusMessage;

  List<ProdutoCatalogo> get produtos => _produtos;
  ProdutoCatalogo? get selectedProduto => _selectedProduto;
  String get searchQuery => _searchQuery;
  CsvPreviewResult? get csvPreview => _csvPreview;
  String get pendingCsvContent => _pendingCsvContent;
  String? get pendingCsvFileName => _pendingCsvFileName;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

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
    return (error is CatalogoApiException && error.statusCode == 401) ||
        (error is AdminApiException && error.statusCode == 401);
  }

  Future<void> loadProdutos({String? query}) async {
    if (query != null) {
      _searchQuery = query;
    }
    await _runBusy(() async {
      _produtos = await sessionController.runAuthenticated(
        (token) => apiClient.listProdutos(
          accessToken: token,
          query: _searchQuery,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      if (_selectedProduto != null) {
        final selectedId = _selectedProduto!.id;
        ProdutoCatalogo? match;
        for (final p in _produtos) {
          if (p.id == selectedId) {
            match = p;
            break;
          }
        }
        _selectedProduto = match;
      }
    });
  }

  void selectProduto(ProdutoCatalogo? produto) {
    _selectedProduto = produto;
    _errorMessage = null;
    _safeNotifyListeners();
  }

  Future<ProdutoCatalogo?> saveProduto({
    String? produtoId,
    required ProdutoDraftInput draft,
  }) async {
    ProdutoCatalogo? saved;
    await _runBusy(() async {
      saved = await sessionController.runAuthenticated(
        (token) => produtoId == null
            ? apiClient.createProduto(accessToken: token, draft: draft)
            : apiClient.updateProduto(
                accessToken: token,
                produtoId: produtoId,
                draft: draft,
              ),
        isUnauthorized: _isUnauthorizedError,
      );
      _selectedProduto = saved;
      _produtos = await sessionController.runAuthenticated(
        (token) => apiClient.listProdutos(
          accessToken: token,
          query: _searchQuery,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _statusMessage = produtoId == null
          ? 'Produto ${saved!.codigoInterno} cadastrado.'
          : 'Produto ${saved!.codigoInterno} atualizado.';
    });
    return saved;
  }

  Future<ProdutoCatalogo?> uploadFotoForSelected({
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final target = _selectedProduto;
    if (target == null) return null;
    ProdutoCatalogo? updated;
    await _runBusy(() async {
      updated = await sessionController.runAuthenticated(
        (token) => apiClient.uploadFoto(
          accessToken: token,
          produtoId: target.id,
          fileName: fileName,
          contentType: contentType,
          bytes: bytes,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _selectedProduto = updated;
      _produtos = [
        for (final p in _produtos)
          if (p.id == updated!.id) updated! else p,
      ];
      _statusMessage = 'Foto e miniatura WebP gravadas em S3.';
    });
    return updated;
  }

  Future<CatalogoDownloadedFile?> fetchCsvTemplate() async {
    CatalogoDownloadedFile? file;
    await _runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadCsvTemplate(accessToken: token),
        isUnauthorized: _isUnauthorizedError,
      );
      _statusMessage = 'Planilha CSV modelo pronta.';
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
          csvContent: _pendingCsvContent,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      if (_csvPreview!.errorCount > 0) {
        _errorMessage =
            'Pre-visualizacao encontrou ${_csvPreview!.errorCount} linha(s) com erro.';
      } else {
        _statusMessage =
            'Pre-visualizacao pronta: ${_csvPreview!.validCount} Produto(s) validos para importacao.';
      }
    });
  }

  Future<void> confirmCsv() async {
    if (!canConfirmCsv) return;
    await _runBusy(() async {
      final result = await sessionController.runAuthenticated(
        (token) => apiClient.confirmCsv(
          accessToken: token,
          csvContent: _pendingCsvContent,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _csvPreview = null;
      _pendingCsvContent = '';
      _pendingCsvFileName = null;
      _produtos = await sessionController.runAuthenticated(
        (token) => apiClient.listProdutos(
          accessToken: token,
          query: _searchQuery,
        ),
        isUnauthorized: _isUnauthorizedError,
      );
      _statusMessage =
          'CSV confirmado: ${result.createdCount} criado(s), ${result.updatedCount} atualizado(s).';
    });
  }

  Future<void> _runBusy(Future<void> Function() action) async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    _safeNotifyListeners();
    try {
      await action();
    } on CatalogoApiException catch (e) {
      _errorMessage = e.message;
    } on AdminApiException catch (e) {
      _errorMessage = e.message;
    } finally {
      _isBusy = false;
      _safeNotifyListeners();
    }
  }
}
