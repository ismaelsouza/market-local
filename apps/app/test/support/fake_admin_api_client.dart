import 'package:wayfinder_app/admin/admin_api_client.dart';
import 'package:wayfinder_app/admin/admin_models.dart';

class FakeAdminApiClient implements AdminApiClient {
  FakeAdminApiClient(
    this.session,
    this.lojas, {
    this.redes = const [],
    this.operadores = const [],
  });

  final AuthSession session;
  final List<LojaSummary> lojas;
  final List<RedeSummary> redes;
  final List<AdminAccount> operadores;

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async =>
      session;

  @override
  Future<AuthSession> refresh({required String refreshToken}) async => session;

  @override
  Future<void> logout({required String refreshToken}) async {}

  @override
  Future<List<RedeSummary>> listRedes({required String accessToken}) async =>
      redes;

  @override
  Future<RedeSummary> createRede({
    required String accessToken,
    required String nome,
    required String slug,
  }) =>
      throw UnimplementedError();

  @override
  Future<AdminAccount> createRedeAdmin({
    required String accessToken,
    required String redeId,
    required String email,
    required String password,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<LojaSummary>> listLojas({required String accessToken}) async =>
      lojas;

  @override
  Future<LojaSummary> createLoja({
    required String accessToken,
    required String codigo,
    required String nome,
    double? latitude,
    double? longitude,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<AdminAccount>> listOperadores({
    required String accessToken,
  }) async =>
      operadores;

  @override
  Future<AdminAccount> createOperador({
    required String accessToken,
    required String email,
    required String password,
    required List<String> lojaIds,
  }) =>
      throw UnimplementedError();

  @override
  Future<AdminAccount> reassignOperadorLojas({
    required String accessToken,
    required String accountId,
    required List<String> lojaIds,
  }) =>
      throw UnimplementedError();
}
