import 'package:flutter/foundation.dart';

import '../offline/buyer_models.dart';
import '../offline/buyer_sync_api_client.dart';
import '../offline/store_local_repository.dart';
import 'location_provider.dart';
import 'qr_entry_parser.dart';

class BuyerStoreController extends ChangeNotifier {
  BuyerStoreController({
    required this.apiClient,
    required this.repository,
    LocationProvider? locationProvider,
  }) : _locationProvider = locationProvider ?? defaultLocationProvider;

  final BuyerSyncApiClient apiClient;
  final StoreLocalRepository repository;
  final LocationProvider _locationProvider;

  List<PublicStoreSummary> _remoteStores = const [];
  List<CachedStoreData> _cachedStores = const [];
  GeoCoordinates? _userLocation;
  bool _isLoading = false;
  bool _isSyncing = false;
  bool _disposed = false;
  String? _errorMessage;
  String? _searchQuery;

  List<PublicStoreSummary> get remoteStores => _remoteStores;
  List<CachedStoreData> get cachedStores => _cachedStores;
  GeoCoordinates? get userLocation => _userLocation;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  String? get errorMessage => _errorMessage;

  PublicStoreSummary? get suggestedNearestStore {
    if (_remoteStores.isEmpty) return null;
    final first = _remoteStores.first;
    if (first.distanceMeters != null && first.distanceMeters! <= 2000) {
      return first;
    }
    return null;
  }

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

  Future<void> initialize({String? query}) async {
    _searchQuery = query;
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      _cachedStores = await repository.listCachedStores();
      _userLocation = await _locationProvider();
      try {
        _remoteStores = await apiClient.listStores(
          lat: _userLocation?.latitude,
          lon: _userLocation?.longitude,
          query: _searchQuery,
        );
      } on Object catch (_) {
        _remoteStores = const [];
        if (_cachedStores.isEmpty) {
          _errorMessage =
              'Sem conexao com o servidor. Conecte-se para baixar a primeira Loja.';
        }
      }
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> refreshCachedStores() async {
    _cachedStores = await repository.listCachedStores();
    _safeNotify();
  }

  Future<StoreSyncOutcome?> openStoreById(String lojaId) async {
    _isSyncing = true;
    _errorMessage = null;
    _safeNotify();
    try {
      final outcome = await repository.syncStore(
        lojaId: lojaId,
        apiClient: apiClient,
      );
      _cachedStores = await repository.listCachedStores();
      return outcome;
    } on StoreSyncException catch (e) {
      _errorMessage = e.message;
      return null;
    } on Object catch (_) {
      _errorMessage =
          'Nao foi possivel baixar esta Loja sem conexao e nao ha cache local.';
      return null;
    } finally {
      _isSyncing = false;
      _safeNotify();
    }
  }

  Future<StoreSyncOutcome?> openFromEntryQr(String qrPayload) async {
    final lojaId = parseEntryQrLojaId(qrPayload);
    if (lojaId == null) {
      _errorMessage = 'QR Code de entrada nao reconhecido para uma Loja.';
      _safeNotify();
      return null;
    }
    return openStoreById(lojaId);
  }

  Future<void> clearOfflineCache() async {
    await repository.clearAllCache();
    _cachedStores = const [];
    _safeNotify();
  }
}
