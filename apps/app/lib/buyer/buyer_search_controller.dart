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
  bool get isSearching => _isSearching;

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
    _safeNotify();
  }

  Future<void> _runSearch() async {
    _isSearching = true;
    _safeNotify();
    try {
      _results = await repository.searchProdutos(
        lojaId: store.manifest.lojaId,
        query: _activeEan != null ? '' : _query,
        categoria: _selectedCategoria,
        ean: _activeEan,
      );
    } finally {
      _isSearching = false;
      _safeNotify();
    }
  }
}
