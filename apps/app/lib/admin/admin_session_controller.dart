import 'package:flutter/foundation.dart';

import '../shared/api_http_client.dart';
import '../shared/safe_change_notifier.dart';
import 'admin_api_client.dart';
import 'admin_models.dart';

class AdminSessionController extends ChangeNotifier
    with SafeChangeNotifier, BusyStateMixin {
  AdminSessionController({required this.apiClient});

  final AdminApiClient apiClient;

  AuthSession? _session;
  List<RedeSummary> _redes = const [];
  List<LojaSummary> _lojas = const [];
  List<AdminAccount> _operadores = const [];
  Future<AuthSession>? _refreshFuture;

  AuthSession? get session => _session;
  List<RedeSummary> get redes => _redes;
  List<LojaSummary> get lojas => _lojas;
  List<AdminAccount> get operadores => _operadores;

  Future<void> login({
    required String email,
    required String password,
  }) async {
    await runBusy(
      () async {
        _session = await apiClient.login(email: email, password: password);
        await _loadRoleData();
      },
      onApiError: (_) => _session = null,
    );
  }

  Future<void> reloadWorkspaceData() async {
    if (_session == null) return;
    await runBusy(_loadRoleData);
  }

  Future<void> createRede({
    required String nome,
    required String slug,
  }) async {
    await runBusy(() async {
      final created = await _withSessionRefresh(
        (token) => apiClient.createRede(
          accessToken: token,
          nome: nome,
          slug: slug,
        ),
      );
      _redes = [..._redes, created];
      setFeedback(status: 'Rede ${created.nome} criada.');
    });
  }

  Future<void> createRedeAdmin({
    required String redeId,
    required String email,
    required String password,
  }) async {
    await runBusy(() async {
      final created = await _withSessionRefresh(
        (token) => apiClient.createRedeAdmin(
          accessToken: token,
          redeId: redeId,
          email: email,
          password: password,
        ),
      );
      setFeedback(status: 'Admin da Rede ${created.email} criado.');
    });
  }

  Future<void> createLoja({
    required String codigo,
    required String nome,
    double? latitude,
    double? longitude,
  }) async {
    await runBusy(() async {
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
      setFeedback(status: 'Loja ${created.nome} cadastrada.');
    });
  }

  Future<void> createOperador({
    required String email,
    required String password,
    required List<String> lojaIds,
  }) async {
    await runBusy(() async {
      final created = await _withSessionRefresh(
        (token) => apiClient.createOperador(
          accessToken: token,
          email: email,
          password: password,
          lojaIds: lojaIds,
        ),
      );
      _operadores = [..._operadores, created];
      setFeedback(status: 'Operador ${created.email} vinculado.');
    });
  }

  Future<void> reassignOperadorLojas({
    required String accountId,
    required List<String> lojaIds,
  }) async {
    await runBusy(() async {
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
      setFeedback(status: 'Lojas do Operador ${updated.email} atualizadas.');
    });
  }

  Future<void> logout() async {
    final current = _session;
    _clearSessionState();
    safeNotifyListeners();
    if (current != null) {
      try {
        await apiClient.logout(refreshToken: current.refreshToken);
      } catch (_) {}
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
    Future<T> Function(String accessToken) call,
  ) =>
      _withSessionRefresh(call);

  Future<T> _withSessionRefresh<T>(
    Future<T> Function(String accessToken) call,
  ) async {
    final current = _session;
    if (current == null) {
      throw const ApiException(401, 'Sessao nao autenticada');
    }

    try {
      return await call(current.accessToken);
    } on ApiException catch (error) {
      if (!error.isUnauthorized) {
        rethrow;
      }

      try {
        final refreshed = await _refreshSession(current.refreshToken);
        return await call(refreshed.accessToken);
      } on ApiException catch (refreshError) {
        if (refreshError.isUnauthorized) {
          _clearSessionState(
            error: 'Sessao expirada ou revogada. Faca login novamente.',
          );
          safeNotifyListeners();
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
    setFeedback(error: error);
  }
}
