import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wayfinder_app/admin/admin_api_client.dart';
import 'package:wayfinder_app/admin/admin_models.dart';
import 'package:wayfinder_app/admin/admin_panel_screen.dart';
import 'package:wayfinder_app/admin/admin_session_controller.dart';
import 'package:wayfinder_app/design_system/wayfinder_theme.dart';
import 'package:wayfinder_app/shared/api_http_client.dart';

class BoundaryAdminApiStub implements AdminApiClient {
  BoundaryAdminApiStub({
    required this.loginSession,
    this.initialRedes = const [],
    this.initialLojas = const [],
    this.initialOperadores = const [],
    this.refreshedSession,
    this.failFirstAuthorizedCallWith401 = false,
    this.failRefreshWith401 = false,
  });

  final AuthSession loginSession;
  final List<RedeSummary> initialRedes;
  final List<LojaSummary> initialLojas;
  final List<AdminAccount> initialOperadores;
  final AuthSession? refreshedSession;
  bool failFirstAuthorizedCallWith401;
  bool failRefreshWith401;

  int createLojaCalls = 0;
  Map<String, Object?>? lastCreateOperadorInput;
  List<String>? lastReassignedLojas;

  void _consumeUnauthorizedInjection() {
    if (failFirstAuthorizedCallWith401) {
      failFirstAuthorizedCallWith401 = false;
      throw const ApiException(401, 'Token de acesso expirado');
    }
  }

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    return loginSession;
  }

  @override
  Future<AuthSession> refresh({required String refreshToken}) async {
    if (failRefreshWith401 || refreshedSession == null) {
      throw const ApiException(401, 'Sessao revogada');
    }
    return refreshedSession!;
  }

  @override
  Future<void> logout({required String refreshToken}) async {}

  @override
  Future<List<RedeSummary>> listRedes({required String accessToken}) async {
    _consumeUnauthorizedInjection();
    return initialRedes;
  }

  @override
  Future<RedeSummary> createRede({
    required String accessToken,
    required String nome,
    required String slug,
  }) async {
    _consumeUnauthorizedInjection();
    return RedeSummary(id: 'rede-nova', nome: nome, slug: slug);
  }

  @override
  Future<AdminAccount> createRedeAdmin({
    required String accessToken,
    required String redeId,
    required String email,
    required String password,
  }) async {
    _consumeUnauthorizedInjection();
    return AdminAccount(
      id: 'acc-novo',
      email: email,
      role: AdminRole.adminRede,
      redeId: redeId,
    );
  }

  @override
  Future<List<LojaSummary>> listLojas({required String accessToken}) async {
    _consumeUnauthorizedInjection();
    return initialLojas;
  }

  @override
  Future<LojaSummary> createLoja({
    required String accessToken,
    required String codigo,
    required String nome,
    double? latitude,
    double? longitude,
  }) async {
    _consumeUnauthorizedInjection();
    createLojaCalls += 1;
    return LojaSummary(
      id: 'loja-nova',
      redeId: loginSession.account.redeId ?? 'rede-a',
      codigo: codigo,
      nome: nome,
      latitude: latitude,
      longitude: longitude,
    );
  }

  @override
  Future<List<AdminAccount>> listOperadores({
    required String accessToken,
  }) async {
    _consumeUnauthorizedInjection();
    return initialOperadores;
  }

  @override
  Future<AdminAccount> createOperador({
    required String accessToken,
    required String email,
    required String password,
    required List<String> lojaIds,
  }) async {
    _consumeUnauthorizedInjection();
    lastCreateOperadorInput = {
      'email': email,
      'loja_ids': List<String>.from(lojaIds),
    };
    return AdminAccount(
      id: 'op-novo',
      email: email,
      role: AdminRole.operadorLoja,
      redeId: loginSession.account.redeId,
      lojaIds: lojaIds,
    );
  }

  @override
  Future<AdminAccount> reassignOperadorLojas({
    required String accessToken,
    required String accountId,
    required List<String> lojaIds,
  }) async {
    _consumeUnauthorizedInjection();
    lastReassignedLojas = List<String>.from(lojaIds);
    return AdminAccount(
      id: accountId,
      email: 'op1@horizonte.dev',
      role: AdminRole.operadorLoja,
      redeId: loginSession.account.redeId,
      lojaIds: lojaIds,
    );
  }
}

Widget _wrapPanel(AdminSessionController controller) {
  return MaterialApp(
    theme: WayfinderTheme.light(),
    home: AdminPanelScreen(controller: controller),
  );
}

Future<void> _signIn(
  WidgetTester tester, {
  required String email,
  required String password,
}) async {
  await tester.enterText(find.byKey(const Key('login-email-field')), email);
  await tester.enterText(
    find.byKey(const Key('login-password-field')),
    password,
  );
  await tester.tap(find.byKey(const Key('login-submit-btn')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Admin da Plataforma gerencia Redes sem controles de Loja',
    (tester) async {
      final api = BoundaryAdminApiStub(
        loginSession: const AuthSession(
          accessToken: 't1',
          refreshToken: 'r1',
          account: AdminAccount(
            id: 'acc-plataforma',
            email: 'plataforma@marketlocal.dev',
            role: AdminRole.adminPlataforma,
          ),
        ),
        initialRedes: const [
          RedeSummary(
            id: 'rede-a',
            nome: 'Rede Horizonte',
            slug: 'rede-horizonte',
          ),
        ],
      );
      final controller = AdminSessionController(apiClient: api);
      await tester.pumpWidget(_wrapPanel(controller));

      await _signIn(
        tester,
        email: 'plataforma@marketlocal.dev',
        password: '123',
      );

      expect(find.text('Rede Horizonte'), findsWidgets);
      expect(find.byKey(const Key('create-rede-btn')), findsOneWidget);
      expect(find.byKey(const Key('create-rede-admin-btn')), findsOneWidget);
      expect(find.byKey(const Key('create-loja-btn')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('rede-nome-field')),
        'Mercantil Sul',
      );
      await tester.enterText(
        find.byKey(const Key('rede-slug-field')),
        'mercantil-sul',
      );
      await tester.ensureVisible(find.byKey(const Key('create-rede-btn')));
      await tester.tap(find.byKey(const Key('create-rede-btn')));
      await tester.pumpAndSettle();

      expect(find.text('Mercantil Sul'), findsWidgets);
    },
  );

  testWidgets(
    'Admin da Rede valida coordenadas, renova sessao via refresh, cria Loja/Operador, reatribui Lojas e limpa estado ao sair',
    (tester) async {
      const account = AdminAccount(
        id: 'acc-admin-a',
        email: 'admin@horizonte.dev',
        role: AdminRole.adminRede,
        redeId: 'rede-a',
      );
      final api = BoundaryAdminApiStub(
        loginSession: const AuthSession(
          accessToken: 'acc-1',
          refreshToken: 'ref-1',
          account: account,
        ),
        refreshedSession: const AuthSession(
          accessToken: 'acc-2',
          refreshToken: 'ref-2',
          account: account,
        ),
        initialLojas: const [
          LojaSummary(
            id: 'loja-a1',
            redeId: 'rede-a',
            codigo: 'LJ-01',
            nome: 'Loja Centro',
          ),
        ],
        initialOperadores: const [
          AdminAccount(
            id: 'op-1',
            email: 'op1@horizonte.dev',
            role: AdminRole.operadorLoja,
            redeId: 'rede-a',
            lojaIds: ['loja-a1'],
          ),
        ],
      );
      final controller = AdminSessionController(apiClient: api);
      await tester.pumpWidget(_wrapPanel(controller));

      await _signIn(
        tester,
        email: 'admin@horizonte.dev',
        password: '123',
      );

      expect(find.textContaining('Loja Centro'), findsWidgets);
      expect(find.textContaining('Offline pronto'), findsNothing);
      expect(find.text('op1@horizonte.dev'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('loja-codigo-field')), 'LJ-03');
      await tester.enterText(find.byKey(const Key('loja-nome-field')), 'Loja Jardins');
      await tester.enterText(find.byKey(const Key('loja-lat-field')), 'abc');
      await tester.ensureVisible(find.byKey(const Key('create-loja-btn')));
      await tester.tap(find.byKey(const Key('create-loja-btn')));
      await tester.pumpAndSettle();

      expect(api.createLojaCalls, 0);
      expect(find.textContaining('Coordenadas'), findsOneWidget);

      api.failFirstAuthorizedCallWith401 = true;
      await tester.enterText(find.byKey(const Key('loja-lat-field')), '-23.56');
      await tester.enterText(find.byKey(const Key('loja-lon-field')), '-46.66');
      await tester.ensureVisible(find.byKey(const Key('create-loja-btn')));
      await tester.tap(find.byKey(const Key('create-loja-btn')));
      await tester.pumpAndSettle();

      expect(api.createLojaCalls, 1);
      expect(controller.session?.accessToken, 'acc-2');
      expect(find.textContaining('Coordenadas'), findsNothing);
      expect(find.textContaining('Loja Jardins'), findsWidgets);

      await tester.ensureVisible(find.byKey(const Key('operador-email-field')));
      await tester.enterText(
        find.byKey(const Key('operador-email-field')),
        'novo-op@horizonte.dev',
      );
      await tester.enterText(
        find.byKey(const Key('operador-password-field')),
        'SenhaOp#2026',
      );
      await tester.ensureVisible(find.byKey(const Key('op-loja-check-loja-a1')));
      await tester.tap(find.byKey(const Key('op-loja-check-loja-a1')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('create-operador-btn')));
      await tester.tap(find.byKey(const Key('create-operador-btn')));
      await tester.pumpAndSettle();

      expect(api.lastCreateOperadorInput, {
        'email': 'novo-op@horizonte.dev',
        'loja_ids': ['loja-a1'],
      });
      expect(
        find.widgetWithText(ListTile, 'novo-op@horizonte.dev'),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const Key('edit-operador-lojas-op-1')),
      );
      await tester.tap(find.byKey(const Key('edit-operador-lojas-op-1')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('reassign-loja-check-loja-nova')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('save-reassign-lojas-btn')));
      await tester.pumpAndSettle();

      expect(api.lastReassignedLojas, ['loja-a1', 'loja-nova']);
      expect(find.text('2 Loja(s) atribuida(s)'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('loja-lat-field')), 'invalido');
      await tester.ensureVisible(find.byKey(const Key('create-loja-btn')));
      await tester.tap(find.byKey(const Key('create-loja-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Coordenadas'), findsOneWidget);

      await tester.tap(find.byKey(const Key('logout-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('login-submit-btn')), findsOneWidget);
      expect(find.textContaining('Coordenadas'), findsNothing);
    },
  );

  testWidgets(
    'Operador da Loja ve apenas Lojas recebidas da API e volta ao login se o refresh falhar',
    (tester) async {
      final api = BoundaryAdminApiStub(
        loginSession: const AuthSession(
          accessToken: 'op-acc',
          refreshToken: 'op-ref',
          account: AdminAccount(
            id: 'acc-op-1',
            email: 'op1@horizonte.dev',
            role: AdminRole.operadorLoja,
            redeId: 'rede-a',
            lojaIds: ['loja-a1'],
          ),
        ),
        initialLojas: const [
          LojaSummary(
            id: 'loja-a1',
            redeId: 'rede-a',
            codigo: 'LJ-01',
            nome: 'Loja Centro',
          ),
        ],
      );
      final controller = AdminSessionController(apiClient: api);
      await tester.pumpWidget(_wrapPanel(controller));

      await _signIn(
        tester,
        email: 'op1@horizonte.dev',
        password: '123',
      );

      expect(find.textContaining('Loja Centro'), findsOneWidget);
      expect(find.byKey(const Key('create-loja-btn')), findsNothing);
      expect(find.byKey(const Key('create-rede-btn')), findsNothing);

      api.failFirstAuthorizedCallWith401 = true;
      api.failRefreshWith401 = true;
      await controller.reloadWorkspaceData();
      await tester.pumpAndSettle();

      expect(controller.session, isNull);
      expect(find.byKey(const Key('login-submit-btn')), findsOneWidget);
    },
  );
}
