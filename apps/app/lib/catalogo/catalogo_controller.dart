import 'package:flutter/foundation.dart';

import '../admin/admin_session_controller.dart';
import '../shared/api_http_client.dart';
import '../shared/safe_change_notifier.dart';
import 'catalogo_api_client.dart';
import 'catalogo_models.dart';

class CatalogoController extends ChangeNotifier
    with SafeChangeNotifier, BusyStateMixin {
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

  List<ProdutoCatalogo> get produtos => _produtos;
  ProdutoCatalogo? get selectedProduto => _selectedProduto;
  CsvPreviewResult? get csvPreview => _csvPreview;
  String? get pendingCsvFileName => _pendingCsvFileName;

  bool get canConfirmCsv =>
      !isBusy &&
      _csvPreview != null &&
      _csvPreview!.errorCount == 0 &&
      _csvPreview!.validCount > 0 &&
      _pendingCsvContent.trim().isNotEmpty;

  Future<void> loadProdutos({String? query}) async {
    if (query != null) {
      _searchQuery = query;
    }
    await runBusy(() async {
      _produtos = await sessionController.runAuthenticated(
        (token) => apiClient.listProdutos(
          accessToken: token,
          query: _searchQuery,
        ),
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
    clearError();
    safeNotifyListeners();
  }

  Future<ProdutoCatalogo?> saveProduto({
    String? produtoId,
    required ProdutoDraftInput draft,
  }) async {
    ProdutoCatalogo? saved;
    await runBusy(() async {
      saved = await sessionController.runAuthenticated(
        (token) => produtoId == null
            ? apiClient.createProduto(accessToken: token, draft: draft)
            : apiClient.updateProduto(
                accessToken: token,
                produtoId: produtoId,
                draft: draft,
              ),
      );
      _selectedProduto = saved;
      _produtos = await sessionController.runAuthenticated(
        (token) => apiClient.listProdutos(
          accessToken: token,
          query: _searchQuery,
        ),
      );
      setFeedback(
        status: produtoId == null
            ? 'Produto ${saved!.codigoInterno} cadastrado.'
            : 'Produto ${saved!.codigoInterno} atualizado.',
      );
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
    await runBusy(() async {
      updated = await sessionController.runAuthenticated(
        (token) => apiClient.uploadFoto(
          accessToken: token,
          produtoId: target.id,
          fileName: fileName,
          contentType: contentType,
          bytes: bytes,
        ),
      );
      _selectedProduto = updated;
      _produtos = [
        for (final p in _produtos)
          if (p.id == updated!.id) updated! else p,
      ];
      setFeedback(status: 'Foto e miniatura WebP gravadas em S3.');
    });
    return updated;
  }

  Future<DownloadedFile?> fetchCsvTemplate() async {
    DownloadedFile? file;
    await runBusy(() async {
      file = await sessionController.runAuthenticated(
        (token) => apiClient.downloadCsvTemplate(accessToken: token),
      );
      setFeedback(status: 'Planilha CSV modelo pronta.');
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
          csvContent: _pendingCsvContent,
        ),
      );
      if (_csvPreview!.errorCount > 0) {
        setFeedback(
          error:
              'Pre-visualizacao encontrou ${_csvPreview!.errorCount} linha(s) com erro.',
        );
      } else {
        setFeedback(
          status:
              'Pre-visualizacao pronta: ${_csvPreview!.validCount} Produto(s) validos para importacao.',
        );
      }
    });
  }

  Future<void> confirmCsv() async {
    if (!canConfirmCsv) return;
    await runBusy(() async {
      final result = await sessionController.runAuthenticated(
        (token) => apiClient.confirmCsv(
          accessToken: token,
          csvContent: _pendingCsvContent,
        ),
      );
      _csvPreview = null;
      _pendingCsvContent = '';
      _pendingCsvFileName = null;
      _produtos = await sessionController.runAuthenticated(
        (token) => apiClient.listProdutos(
          accessToken: token,
          query: _searchQuery,
        ),
      );
      setFeedback(
        status:
            'CSV confirmado: ${result.createdCount} criado(s), ${result.updatedCount} atualizado(s).',
      );
    });
  }
}
