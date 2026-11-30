import 'package:flutter/foundation.dart';

import '../offline/buyer_models.dart';
import '../offline/buyer_sync_api_client.dart';
import '../offline/store_local_repository.dart';

class BuyerSearchController extends ChangeNotifier {
  BuyerSearchController({
    required this.storeOutcome,
    required this.repository,
    required this.apiClient,
  });

  final StoreSyncOutcome storeOutcome;
  final StoreLocalRepository repository;
  final BuyerSyncApiClient apiClient;

  String _query = '';
  String? _selectedCategoria;
  String? _activeEan;
  List<String> _categories = const [];
  List<BuyerProduto> _results = const [];
  Map<String, SectionFallbackMatch> _sectionFallbacks = const {};
  Map<String, List<BuyerProduto>> _similarMappedByProduto = const {};
  final Set<String> _notifiedProdutoIds = {};
  int _pendingOutboxCount = 0;
  int _cachedStoresCount = 0;
  bool _isSearching = false;
  bool _disposed = false;

  CachedStoreData get store => storeOutcome.store;
  String get query => _query;
  String? get selectedCategoria => _selectedCategoria;
  String? get activeEan => _activeEan;
  List<String> get categories => _categories;
  List<BuyerProduto> get results => _results;
  int get cachedStoresCount => _cachedStoresCount;
  int get pendingOutboxCount => _pendingOutboxCount;
  bool get isSearching => _isSearching;

  SectionFallbackMatch? sectionFallbackFor(String produtoId) =>
      _sectionFallbacks[produtoId];

  List<BuyerProduto> similarMappedFor(String produtoId) =>
      _similarMappedByProduto[produtoId] ?? const [];

  bool isNotified(String produtoId) => _notifiedProdutoIds.contains(produtoId);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize() async {
    _categories = await repository.listCategories(store.manifest.lojaId);
    _cachedStoresCount = (await repository.listCachedStores()).length;
    await _refreshPendingOutboxCount();
    await _runSearch();
  }

  Future<void> setQuery(String value) async {
    _query = value;
    _activeEan = null;
    await _runSearch();
  }

  Future<void> toggleCategory(String categoria) async {
    if (_selectedCategoria == categoria) {
      _selectedCategoria = null;
    } else {
      _selectedCategoria = categoria;
    }
    _activeEan = null;
    await _runSearch();
  }

  Future<void> filterByEan(String ean) async {
    final clean = ean.trim();
    if (clean.isEmpty) return;
    _activeEan = clean;
    _query = clean;
    await _runSearch();
  }

  Future<void> clearFilters() async {
    _query = '';
    _selectedCategoria = null;
    _activeEan = null;
    await _runSearch();
  }

  Future<CachedMediaPayload?> loadThumbnail(BuyerProduto produto) {
    return repository.loadMediaOnDemand(
      lojaId: store.manifest.lojaId,
      produtoId: produto.id,
      variant: 'miniatura',
      mediaUrl: produto.miniaturaUrl,
      apiClient: apiClient,
    );
  }

  Future<CachedMediaPayload?> loadOriginalPhoto(BuyerProduto produto) {
    return repository.loadMediaOnDemand(
      lojaId: store.manifest.lojaId,
      produtoId: produto.id,
      variant: 'original',
      mediaUrl: produto.fotoUrl,
      apiClient: apiClient,
    );
  }

  Future<void> clearOfflineCache() async {
    await repository.clearAllCache();
    _cachedStoresCount = 0;
    _sectionFallbacks = const {};
    _similarMappedByProduto = const {};
    _notifiedProdutoIds.clear();
    await _refreshPendingOutboxCount();
    _safeNotify();
  }

  Future<void> recordSectionFallbackOpened(
    BuyerProduto produto,
    SectionFallbackMatch section,
  ) async {
    await _enqueueAndBestEffortFlush(
      OutboxEventRecord(
        idempotencyKey:
            'busca:${store.manifest.lojaId}:${produto.id}:${section.sectionId}',
        lojaId: store.manifest.lojaId,
        tipo: OutboxEventType.buscaSemAlocacao,
        produtoId: produto.id,
        termoBusca: _query.trim().isEmpty ? null : _query.trim(),
        payload: {
          'section_id': section.sectionId,
          'section_nome': section.sectionNome,
        },
        occurredAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> notifyStoreToMap(BuyerProduto produto) async {
    _notifiedProdutoIds.add(produto.id);
    _safeNotify();
    await _enqueueAndBestEffortFlush(
      OutboxEventRecord(
        idempotencyKey: 'avisar:${store.manifest.lojaId}:${produto.id}',
        lojaId: store.manifest.lojaId,
        tipo: OutboxEventType.avisarLojaMapear,
        produtoId: produto.id,
        termoBusca: _query.trim().isEmpty ? null : _query.trim(),
        payload: {
          if (produto.categoria != null) 'categoria': produto.categoria,
        },
        occurredAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<OutboxFlushOutcome> flushPendingOutbox() async {
    final outcome = await repository.flushOutbox(
      apiClient: apiClient,
      lojaId: store.manifest.lojaId,
    );
    await _refreshPendingOutboxCount();
    _safeNotify();
    return outcome;
  }

  Future<void> _enqueueAndBestEffortFlush(OutboxEventRecord event) async {
    await repository.enqueueOutboxEvent(event);
    try {
      await repository.flushOutbox(
        apiClient: apiClient,
        lojaId: store.manifest.lojaId,
      );
    } catch (_) {
      // Offline errors remain queued in SQLite outbox for later flush.
    }
    await _refreshPendingOutboxCount();
    _safeNotify();
  }

  Future<void> _refreshPendingOutboxCount() async {
    final pending = await repository.listPendingOutboxEvents(
      lojaId: store.manifest.lojaId,
    );
    _pendingOutboxCount = pending.length;
  }

  Future<void> _runSearch() async {
    _isSearching = true;
    _safeNotify();
    try {
      final results = await repository.searchProdutos(
        lojaId: store.manifest.lojaId,
        query: _activeEan != null ? '' : _query,
        categoria: _selectedCategoria,
        ean: _activeEan,
      );
      final nextSections = <String, SectionFallbackMatch>{};
      final nextSimilar = <String, List<BuyerProduto>>{};
      for (final prod in results) {
        if (prod.alocacoes.isNotEmpty) continue;
        final section = await repository.findMatchingSection(
          lojaId: store.manifest.lojaId,
          categoria: prod.categoria,
        );
        if (section != null) {
          nextSections[prod.id] = section;
        } else {
          nextSimilar[prod.id] = await repository.findSimilarMappedProdutos(
            lojaId: store.manifest.lojaId,
            produto: prod,
          );
        }
      }
      _results = results;
      _sectionFallbacks = nextSections;
      _similarMappedByProduto = nextSimilar;
    } finally {
      _isSearching = false;
      _safeNotify();
    }
  }
}
