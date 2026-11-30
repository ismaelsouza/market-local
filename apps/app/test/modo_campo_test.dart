import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/admin/admin_api_client.dart';
import 'package:wayfinder_app/admin/admin_models.dart';
import 'package:wayfinder_app/admin/admin_panel_screen.dart';
import 'package:wayfinder_app/admin/admin_session_controller.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_api_client.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_models.dart';
import 'package:wayfinder_app/design_system/wayfinder_theme.dart';
import 'package:wayfinder_app/planta_editor/planta_api_client.dart';

class _CampoAdminStub implements AdminApiClient {
  _CampoAdminStub(this.session, this.lojas);

  final AuthSession session;
  final List<LojaSummary> lojas;

  @override
  Future<AuthSession> login({required String email, required String password}) async =>
      session;

  @override
  Future<AuthSession> refresh({required String refreshToken}) async => session;

  @override
  Future<void> logout({required String refreshToken}) async {}

  @override
  Future<List<RedeSummary>> listRedes({required String accessToken}) async => const [];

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
  Future<List<LojaSummary>> listLojas({required String accessToken}) async => lojas;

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
  Future<List<AdminAccount>> listOperadores({required String accessToken}) async => const [];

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

class _CampoPlantaStub implements PlantaApiClient {
  _CampoPlantaStub(this.current);

  PlantaRecord current;

  @override
  Future<PlantaWorkspace> getActivePlanta({
    required String accessToken,
    required String lojaId,
  }) async =>
      PlantaWorkspace(planta: current, versoes: const []);

  @override
  Future<PlantaDraftSaveResult> saveDraft({
    required String accessToken,
    required String lojaId,
    required PlantaDocument rascunho,
    ReferenciaFundoCalibracao? referenciaFundo,
    bool confirmarRemocaoPosicoes = false,
  }) async {
    current = PlantaRecord(
      id: current.id,
      lojaId: lojaId,
      nome: current.nome,
      andar: current.andar,
      ordem: current.ordem,
      ativa: current.ativa,
      versaoPlanta: current.versaoPlanta,
      rascunho: rascunho,
      georreferenciamento: current.georreferenciamento,
      referenciaFundo: current.referenciaFundo,
    );
    return PlantaDraftSaveResult(planta: current);
  }

  @override
  Future<PosicaoRemovalImpact> checkPosicoesImpact({
    required String accessToken,
    required String lojaId,
    required List<String> posicaoIds,
  }) async =>
      PosicaoRemovalImpact(impactedProdutosCount: 0, posicaoIds: posicaoIds);

  @override
  Future<ReferenceUploadResult> uploadReferenceBackground({
    required String accessToken,
    required String lojaId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) =>
      throw UnimplementedError();

  @override
  Future<DownloadedReferenceFile?> downloadReferenceBackground({
    required String accessToken,
    required String lojaId,
  }) async =>
      null;

  @override
  Future<PlantaWorkspace> publishPlanta({
    required String accessToken,
    required String lojaId,
  }) async =>
      PlantaWorkspace(planta: current, versoes: const []);

  @override
  Future<PlantaWorkspace> rollbackToVersion({
    required String accessToken,
    required String lojaId,
    required int versao,
  }) async =>
      PlantaWorkspace(planta: current, versoes: const []);

  @override
  Future<AnchorDeactivateResult> deactivateAnchor({
    required String accessToken,
    required String lojaId,
    required String anchorId,
  }) =>
      throw UnimplementedError();

  @override
  Future<DownloadedReferenceFile> downloadAnchorsPdf({
    required String accessToken,
    required String lojaId,
    List<String>? anchorIds,
  }) =>
      throw UnimplementedError();

  @override
  Future<DownloadedReferenceFile> downloadEntryPosterPdf({
    required String accessToken,
    required String lojaId,
  }) =>
      throw UnimplementedError();
}

class _CampoAlocacoesStub implements AlocacoesApiClient {
  int _versaoCatalogo = 1;

  @override
  Future<LojaCatalogoWorkspace> getLojaCatalogo({
    required String accessToken,
    required String lojaId,
    String? query,
  }) async =>
      LojaCatalogoWorkspace(
        lojaId: lojaId,
        versaoCatalogo: _versaoCatalogo,
        versaoPlanta: 1,
        posicoes: const [
          PosicaoResumo(
            id: 'gond-1:esquerda:1',
            codigo: 'C01-E01',
            corredor: 'C01',
            lado: 'esquerda',
          ),
        ],
        produtos: const [],
        versoes: const [],
      );

  @override
  Future<EanLookupOutcome?> findProdutoByEan({
    required String accessToken,
    required String lojaId,
    required String ean,
  }) async {
    if (ean != '7891000100103') return null;
    return EanLookupOutcome(
      lojaId: lojaId,
      versaoCatalogo: _versaoCatalogo,
      disponivelNaLoja: true,
      alocacoes: const [],
      produto: const LojaProdutoCatalogo(
        id: 'prod-1',
        redeId: 'rede-1',
        codigoInterno: 'COD-01',
        nome: 'Cafe Torrado 500g',
        eans: ['7891000100103'],
        disponivelNaLoja: true,
      ),
    );
  }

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
  }) async {
    _versaoCatalogo++;
    return UpsertAlocacaoOutcome(
      alocacao: AlocacaoRecord(
        id: 'aloc-campo-1',
        plantaId: 'p1',
        posicaoId: posicaoId,
        posicaoCodigo: 'C01-E01',
        corredor: 'C01',
        lado: 'esquerda',
        produtoId: produtoId,
        tipo: tipo,
        dica: dica,
      ),
      versaoCatalogo: _versaoCatalogo,
      versaoPlanta: 1,
      versoes: const [],
    );
  }

  @override
  Future<UpsertAlocacaoOutcome> updateAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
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
  Future<AlocacaoDownloadedFile> downloadCsvTemplate({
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
  const operadorSession = AuthSession(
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

  void expectMinTapTarget(WidgetTester tester, Key key) {
    final size = tester.getSize(find.byKey(key));
    expect(size.width, greaterThanOrEqualTo(48.0), reason: '$key width');
    expect(size.height, greaterThanOrEqualTo(48.0), reason: '$key height');
  }

  testWidgets('Modo Campo celular aplica alvos >= 48dp, ajusta Planta em passos de 0,25 m e bipa EAN na Posicao', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final initialDoc = const PlantaDocument(
      schemaVersion: 1,
      blocks: [
        WalkableBoundaryBlock(
          id: 'wb-1',
          x: 0,
          y: 0,
          width: 14,
          height: 12,
          label: 'Salao',
        ),
        OpeningBlock(
          id: 'open-main',
          x: 4,
          y: 0,
          width: 3,
          rotation: 0,
          kind: OpeningKind.entradaPrincipal,
        ),
        GondolaRunBlock(
          id: 'gond-1',
          x: 3,
          y: 3,
          length: 4,
          depth: 1,
          rotation: 0,
          corredor: 'C01',
          modulos: 2,
          lados: GondolaLados.ambos,
        ),
        AnchorBlock(
          id: 'anc-1',
          codigo: 'ANC-01',
          x: 5,
          y: 1.5,
          rotation: 0,
          ativa: true,
        ),
      ],
    );
    final plantaStub = _CampoPlantaStub(
      PlantaRecord(
        id: 'p1',
        lojaId: 'loja-1',
        nome: 'Terreo',
        andar: 0,
        ordem: 0,
        ativa: true,
        versaoPlanta: 1,
        rascunho: initialDoc,
      ),
    );
    final alocStub = _CampoAlocacoesStub();
    final sessionCtrl = AdminSessionController(
      apiClient: _CampoAdminStub(operadorSession, lojas),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: WayfinderTheme.light(),
        home: AdminPanelScreen(
          controller: sessionCtrl,
          plantaApiClient: plantaStub,
          alocacoesApiClient: alocStub,
          barcodeScanner: (_) async => '7891000100103',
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

    await tester.ensureVisible(
      find.byKey(const Key('open-modo-campo-loja-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-modo-campo-loja-1')));
    await tester.pumpAndSettle();

    // 1. Alternancia explicita das 4 camadas com alvos >= 48x48 dp
    for (final k in const [
      Key('campo-layer-gondolas'),
      Key('campo-layer-posicoes'),
      Key('campo-layer-ancoras'),
      Key('campo-layer-sugestoes'),
    ]) {
      expectMinTapTarget(tester, k);
    }
    await tester.tap(find.byKey(const Key('campo-layer-ancoras')));
    await tester.pumpAndSettle();

    // 2. Selecao-primeiro no canvas abre painel inferior com passo +-0,25 m >= 48x48 dp
    final canvasTopLeft = tester.getTopLeft(
      find.byKey(const Key('planta-custom-paint')),
    );
    // Centro da gondola C01 (x=5.0, y=3.5) -> px (40+180, 40+126) = (220, 166)
    await tester.tapAt(canvasTopLeft + const Offset(220, 166));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('campo-bottom-panel')), findsOneWidget);
    for (final k in const [
      Key('campo-step-left'),
      Key('campo-step-right'),
      Key('campo-step-up'),
      Key('campo-step-down'),
      Key('campo-rotate-btn'),
      Key('campo-save-planta-btn'),
    ]) {
      expectMinTapTarget(tester, k);
    }

    await tester.tap(find.byKey(const Key('campo-step-right')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('campo-save-planta-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Rascunho da Planta salvo no servidor.'), findsOneWidget);
    final movedGondola = plantaStub.current.rascunho.blocks
        .whereType<GondolaRunBlock>()
        .single;
    expect(movedGondola.x, closeTo(3.25, 1e-6));

    // 3. Seleciona uma Posicao e bipa codigo EAN pela camera -> cria Alocacao direto no corredor
    final currentCanvasTopLeft = tester.getTopLeft(
      find.byKey(const Key('planta-custom-paint')),
    );
    final posicoes = PlantaEngine.generatePosicoes(plantaStub.current.rascunho);
    final firstPos = posicoes.first;
    final posPx = Offset(40.0 + firstPos.ponto.x * 36.0, 40.0 + firstPos.ponto.y * 36.0);
    await tester.tapAt(currentCanvasTopLeft + posPx);
    await tester.pumpAndSettle();

    expect(find.textContaining(firstPos.codigo), findsWidgets);
    expectMinTapTarget(tester, const Key('campo-scan-ean-btn'));
    await tester.tap(find.byKey(const Key('campo-scan-ean-btn')));
    await tester.pumpAndSettle();

    expect(find.text('COD-01 · Cafe Torrado 500g'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('campo-alocacao-dica-field')),
      'Altura dos olhos, ponta da gondola',
    );
    expectMinTapTarget(tester, const Key('campo-save-alocacao-btn'));
    await tester.tap(find.byKey(const Key('campo-save-alocacao-btn')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Alocacao salva em C01-E01 (Altura dos olhos, ponta da gondola) (versao_catalogo 2).',
      ),
      findsOneWidget,
    );
    expect(find.text('vP 1 · vC 2'), findsOneWidget);
  });
}
