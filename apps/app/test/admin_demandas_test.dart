import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wayfinder_app/admin/admin_models.dart';
import 'package:wayfinder_app/admin/admin_panel_screen.dart';
import 'package:wayfinder_app/admin/admin_session_controller.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_api_client.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_models.dart';
import 'package:wayfinder_app/demandas/demandas_api_client.dart';
import 'package:wayfinder_app/demandas/demandas_models.dart';
import 'package:wayfinder_app/design_system/wayfinder_theme.dart';
import 'package:wayfinder_app/shared/api_http_client.dart';

import 'support/fake_admin_api_client.dart';

class _DemandasClientStub implements DemandasApiClient {
  @override
  Future<List<DemandaSemLocalizacaoItem>> listMaisProcuradosSemLocalizacao({
    required String accessToken,
    required String lojaId,
  }) async {
    return [
      DemandaSemLocalizacaoItem(
        produtoId: 'prod-pap',
        codigoInterno: 'COD-PAP',
        nome: 'Páprica Defumada 50g',
        marca: 'Kitano',
        categoria: 'Especiarias',
        avisarLojaCount: 7,
        buscaSemAlocacaoCount: 2,
        totalDemandas: 9,
        ultimaDemandaEm: DateTime.utc(2026, 11, 30, 3, 0),
      ),
      DemandaSemLocalizacaoItem(
        produtoId: 'prod-iog',
        codigoInterno: 'COD-IOG',
        nome: 'Iogurte Grego 400g',
        categoria: 'Laticínios',
        avisarLojaCount: 2,
        buscaSemAlocacaoCount: 1,
        totalDemandas: 3,
        ultimaDemandaEm: DateTime.utc(2026, 11, 30, 2, 0),
      ),
    ];
  }
}

class _DemandasAlocacoesStub implements AlocacoesApiClient {
  @override
  Future<LojaCatalogoWorkspace> getLojaCatalogo({
    required String accessToken,
    required String lojaId,
    String? query,
  }) async {
    return LojaCatalogoWorkspace(
      lojaId: lojaId,
      versaoCatalogo: 1,
      versaoPlanta: 1,
      posicoes: const [
        PosicaoResumo(
          id: 'gond-1:esquerda:1',
          codigo: 'C01-E01',
          corredor: 'C01',
          lado: 'esquerda',
        ),
      ],
      produtos: const [
        LojaProdutoCatalogo(
          id: 'prod-iog',
          redeId: 'rede-1',
          codigoInterno: 'COD-IOG',
          nome: 'Iogurte Grego 400g',
          disponivelNaLoja: true,
        ),
        LojaProdutoCatalogo(
          id: 'prod-pap',
          redeId: 'rede-1',
          codigoInterno: 'COD-PAP',
          nome: 'Páprica Defumada 50g',
          disponivelNaLoja: true,
        ),
      ],
      versoes: const [],
    );
  }

  @override
  Future<EanLookupOutcome?> findProdutoByEan({
    required String accessToken,
    required String lojaId,
    required String ean,
  }) async =>
      null;

  @override
  Future<DisponibilidadeUpdateOutcome> setDisponibilidade({
    required String accessToken,
    required String lojaId,
    required String produtoId,
    required bool disponivel,
  }) =>
      throw UnimplementedError();

  @override
  Future<UpsertAlocacaoOutcome> upsertAlocacao({
    required String accessToken,
    required String lojaId,
    required String produtoId,
    required String posicaoId,
    required AlocacaoTipo tipo,
    String? dica,
  }) =>
      throw UnimplementedError();

  @override
  Future<DeleteAlocacaoOutcome> deleteAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
  }) =>
      throw UnimplementedError();

  @override
  Future<DownloadedFile> downloadCsvTemplate({
    required String accessToken,
    required String lojaId,
  }) =>
      throw UnimplementedError();

  @override
  Future<AlocacaoCsvPreviewResult> previewCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  }) =>
      throw UnimplementedError();

  @override
  Future<AlocacaoCsvConfirmResult> confirmCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  }) =>
      throw UnimplementedError();

  @override
  Future<LojaCatalogoWorkspace> rollbackCatalogo({
    required String accessToken,
    required String lojaId,
    required int versao,
  }) =>
      throw UnimplementedError();
}

void main() {
  testWidgets('Admin consulta Mais procurados sem localizacao e abre Alocacoes com o Produto pre-selecionado', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const session = AuthSession(
      accessToken: 'acc-op',
      refreshToken: 'ref-op',
      account: AdminAccount(
        id: 'op-1',
        email: 'operador@horizonte.dev',
        role: AdminRole.operadorLoja,
        redeId: 'rede-1',
        lojaIds: ['loja-1'],
      ),
    );
    const lojas = [
      LojaSummary(id: 'loja-1', redeId: 'rede-1', codigo: 'LJ01', nome: 'Centro'),
    ];

    final sessionCtrl = AdminSessionController(
      apiClient: FakeAdminApiClient(session, lojas),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: WayfinderTheme.light(),
        home: AdminPanelScreen(
          controller: sessionCtrl,
          alocacoesApiClient: _DemandasAlocacoesStub(),
          demandasApiClient: _DemandasClientStub(),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('login-email-field')),
      'operador@horizonte.dev',
    );
    await tester.enterText(
      find.byKey(const Key('login-password-field')),
      'Password#123',
    );
    await tester.tap(find.byKey(const Key('login-submit-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('open-demandas-loja-1')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Mais procurados sem localizacao'), findsOneWidget);
    expect(find.textContaining('Páprica Defumada 50g'), findsOneWidget);
    expect(find.textContaining('7 avisos'), findsOneWidget);

    await tester.tap(find.byKey(const Key('demanda-mapear-prod-pap')));
    await tester.pumpAndSettle();

    // Deve abrir AlocacoesLojaScreen com Paprica ja selecionada para alocar em Posicao
    expect(find.text('ALOCACOES · LJ01 Centro'), findsOneWidget);
    expect(find.text('COD-PAP · Páprica Defumada 50g'), findsWidgets);
  });
}
