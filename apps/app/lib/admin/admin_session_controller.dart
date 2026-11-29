import 'package:flutter/foundation.dart';
import 'admin_api_client.dart';
import 'admin_models.dart';

class AdminSessionController extends ChangeNotifier {
  AdminSessionController({required this.apiClient});

  final AdminApiClient apiClient;

  AuthSession? _session;
  List<RedeSummary> _redes = const [];
  List<LojaSummary> _lojas = const [];
  List<AdminAccount> _operadores = const [];
  bool _busy = false;
  String? _errorMessage;
  String? _statusMessage;
  Future<AuthSession>? _refreshFuture;

  AuthSession? get session => _session;
  List<RedeSummary> get redes => _redes;
  List<LojaSummary> get lojas => _lojas;
  List<AdminAccount> get operadores => _operadores;
  bool get isBusy => _busy;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

  Future<void> login({
    required String email,
    required String password,
  }) async {
    await _executeBusy(
      () async {
        _session = await apiClient.login(email: email, password: password);
        await _loadRoleData();
      },
      clearSessionOnError: true,
    );
  }

  Future<void> reloadWorkspaceData() async {
    if (_session == null) return;
    await _executeBusy(_loadRoleData);
  }

  Future<void> createRede({
    required String nome,
    required String slug,
  }) async {
    await _executeBusy(() async {
      final created = await _withSessionRefresh(
        (token) => apiClient.createRede(
          accessToken: token,
          nome: nome,
          slug: slug,
        ),
      );
      _redes = [..._redes, created];
      _statusMessage = 'Rede ${created.nome} criada.';
    });
  }

  Future<void> createRedeAdmin({
    required String redeId,
    required String email,
    required String password,
  }) async {
    await _executeBusy(() async {
      final created = await _withSessionRefresh(
        (token) => apiClient.createRedeAdmin(
          accessToken: token,
          redeId: redeId,
          email: email,
          password: password,
        ),
      );
      _statusMessage = 'Admin da Rede ${created.email} criado.';
    });
  }

  Future<void> createLoja({
    required String codigo,
    required String nome,
    double? latitude,
    double? longitude,
  }) async {
    await _executeBusy(() async {
      final created = await _withSessionRefresh(
        (token) => apiClient.createLoja(
          accessToken: token,
          codigo: codigo,
          nome: nome,
          latitude: latitude,
          longitude: longitude,
        ),
      );
      _lojas = [..._lojas, created];
      _statusMessage = 'Loja ${created.nome} cadastrada.';
    });
  }

  Future<void> createOperador({
    required String email,
    required String password,
    required List<String> lojaIds,
  }) async {
    await _executeBusy(() async {
      final created = await _withSessionRefresh(
        (token) => apiClient.createOperador(
          accessToken: token,
          email: email,
          password: password,
          lojaIds: lojaIds,
        ),
      );
      _operadores = [..._operadores, created];
      _statusMessage = 'Operador ${created.email} vinculado.';
    });
  }

  Future<void> reassignOperadorLojas({
    required String accountId,
    required List<String> lojaIds,
  }) async {
    await _executeBusy(() async {
      final updated = await _withSessionRefresh(
        (token) => apiClient.reassignOperadorLojas(
          accessToken: token,
          accountId: accountId,
          lojaIds: lojaIds,
        ),
      );
      _operadores = [
        for (final op in _operadores)
          if (op.id == updated.id) updated else op,
      ];
      _statusMessage = 'Lojas do Operador ${updated.email} atualizadas.';
    });
  }

  Future<void> logout() async {
    final current = _session;
    _clearSessionState();
    notifyListeners();
    if (current != null) {
      try {
        await apiClient.logout(refreshToken: current.refreshToken);
      } catch (_) {}
    }
  }

  Future<void> _executeBusy(
    Future<void> Function() action, {
    bool clearSessionOnError = false,
  }) async {
    _busy = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();

    try {
      await action();
    } on AdminApiException catch (e) {
      if (clearSessionOnError) {
        _session = null;
      }
      _errorMessage = e.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> _loadRoleData() async {
    final account = _session?.account;
    if (account == null) return;

    if (account.role == AdminRole.adminPlataforma) {
      _redes = await _withSessionRefresh(
        (token) => apiClient.listRedes(accessToken: token),
      );
      _lojas = const [];
      _operadores = const [];
    } else if (account.role == AdminRole.adminRede) {
      _lojas = await _withSessionRefresh(
        (token) => apiClient.listLojas(accessToken: token),
      );
      _operadores = await _withSessionRefresh(
        (token) => apiClient.listOperadores(accessToken: token),
      );
      _redes = const [];
    } else {
      _lojas = await _withSessionRefresh(
        (token) => apiClient.listLojas(accessToken: token),
      );
      _redes = const [];
      _operadores = const [];
    }
  }

  Future<T> runAuthenticated<T>(
    Future<T> Function(String accessToken) call, {
    bool Function(Object error)? isUnauthorized,
  }) async {
    return _withSessionRefresh(call, isUnauthorized: isUnauthorized);
  }

  Future<T> _withSessionRefresh<T>(
    Future<T> Function(String accessToken) call, {
    bool Function(Object error)? isUnauthorized,
  }) async {
    final current = _session;
    if (current == null) {
      throw const AdminApiException(401, 'Sessao nao autenticada');
    }

    try {
      return await call(current.accessToken);
    } catch (error) {
      final unauthorized =
          (error is AdminApiException && error.statusCode == 401) ||
          (isUnauthorized != null && isUnauthorized(error));
      if (!unauthorized) {
        rethrow;
      }

      try {
        final refreshed = await _refreshSession(current.refreshToken);
        return await call(refreshed.accessToken);
      } on AdminApiException catch (refreshError) {
        if (refreshError.statusCode == 401) {
          _clearSessionState(
            error: 'Sessao expirada ou revogada. Faca login novamente.',
          );
          notifyListeners();
        }
        rethrow;
      }
    }
  }

  Future<AuthSession> _refreshSession(String refreshToken) async {
    final existing = _refreshFuture;
    if (existing != null) {
      return existing;
    }

    final future = apiClient.refresh(refreshToken: refreshToken);
    _refreshFuture = future;
    try {
      final refreshed = await future;
      _session = refreshed;
      return refreshed;
    } finally {
      _refreshFuture = null;
    }
  }

  void _clearSessionState({String? error}) {
    _session = null;
    _redes = const [];
    _lojas = const [];
    _operadores = const [];
    _statusMessage = null;
    _errorMessage = error;
  }
}
