import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/admin/admin_api_client.dart';
import 'package:wayfinder_app/admin/admin_models.dart';
import 'package:wayfinder_app/admin/admin_panel_screen.dart';
import 'package:wayfinder_app/admin/admin_session_controller.dart';
import 'package:wayfinder_app/design_system/wayfinder_theme.dart';
import 'package:wayfinder_app/planta_editor/file_downloader.dart';
import 'package:wayfinder_app/planta_editor/planta_api_client.dart';
import 'package:wayfinder_app/planta_editor/reference_file_picker.dart';

// PNG 1x1 transparente valido para testar decodificacao ui.Image em testes headless.
final Uint8List _valid1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _BoundaryAdminStub implements AdminApiClient {
  _BoundaryAdminStub(this.session, this.lojas);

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
  Future<List<AdminAccount>> listOperadores({required String accessToken}) async =>
      const [];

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

class _BoundaryPlantaStub implements PlantaApiClient {
  _BoundaryPlantaStub({
    this.initialPlanta,
    List<PlantaVersaoSummary>? initialVersoes,
    this.impactCountByPosicao = const {},
  }) : versoes = initialVersoes ?? [];

  PlantaRecord? initialPlanta;
  List<PlantaVersaoSummary> versoes;
  final Map<String, int> impactCountByPosicao;

  int saveCalls = 0;
  bool lastConfirmarRemocao = false;
  int publishCalls = 0;
  int? lastRollbackVersao;
  ReferenciaFundoCalibracao? lastSavedReference;
  Uint8List? uploadedBytes;
  String? uploadedContentType;
  Completer<void>? saveGate;
  List<String> retiredAnchorCodes = [];
  String? lastDeactivatedAnchorId;
  int anchorsPdfCalls = 0;
  int entryPosterPdfCalls = 0;

  @override
  Future<PlantaWorkspace> getActivePlanta({
    required String accessToken,
    required String lojaId,
  }) async {
    return PlantaWorkspace(
      planta: initialPlanta,
      versoes: List.of(versoes),
      retiredAnchorCodes: List.of(retiredAnchorCodes),
    );
  }

  @override
  Future<PlantaDraftSaveResult> saveDraft({
    required String accessToken,
    required String lojaId,
    required PlantaDocument rascunho,
    ReferenciaFundoCalibracao? referenciaFundo,
    bool confirmarRemocaoPosicoes = false,
  }) async {
    saveCalls++;
    lastConfirmarRemocao = confirmarRemocaoPosicoes;
    if (saveGate != null) {
      await saveGate!.future;
    }

    if (initialPlanta != null && !confirmarRemocaoPosicoes) {
      final previousIds = PlantaEngine.generatePosicoes(initialPlanta!.rascunho)
          .map((p) => p.id)
          .toSet();
      final nextIds = PlantaEngine.generatePosicoes(rascunho)
          .map((p) => p.id)
          .toSet();
      int impacted = 0;
      for (final removedId in previousIds.difference(nextIds)) {
        impacted += impactCountByPosicao[removedId] ?? 0;
      }
      if (impacted > 0) {
        throw PlantaApiException(
          409,
          '$impacted Produto(s) perderao localizacao.',
          code: 'POSICAO_REMOVAL_CONFIRMATION_REQUIRED',
          impactedProdutosCount: impacted,
        );
      }
    }

    if (referenciaFundo != null) {
      lastSavedReference = referenciaFundo;
    }

    for (final anchor in rascunho.blocks.whereType<AnchorBlock>()) {
      if (!anchor.ativa && !retiredAnchorCodes.contains(anchor.codigo)) {
        retiredAnchorCodes = [...retiredAnchorCodes, anchor.codigo];
      }
    }

    final currentVersao = initialPlanta?.versaoPlanta ?? 0;
    final saved = PlantaRecord(
      id: initialPlanta?.id ?? 'planta-1',
      lojaId: lojaId,
      nome: initialPlanta?.nome ?? 'Planta Principal',
      andar: 0,
      ordem: 0,
      ativa: true,
      versaoPlanta: currentVersao,
      rascunho: rascunho,
      georreferenciamento: rascunho.georreferenciamento,
      referenciaFundo: referenciaFundo ?? initialPlanta?.referenciaFundo,
    );
    initialPlanta = saved;
    return PlantaDraftSaveResult(
      planta: saved,
      retiredAnchorCodes: List.of(retiredAnchorCodes),
    );
  }

  @override
  Future<PosicaoRemovalImpact> checkPosicoesImpact({
    required String accessToken,
    required String lojaId,
    required List<String> posicaoIds,
  }) async {
    int count = 0;
    for (final id in posicaoIds) {
      count += impactCountByPosicao[id] ?? 0;
    }
    return PosicaoRemovalImpact(
      impactedProdutosCount: count,
      posicaoIds: posicaoIds,
    );
  }

  @override
  Future<ReferenceUploadResult> uploadReferenceBackground({
    required String accessToken,
    required String lojaId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) async {
    uploadedBytes = bytes;
    uploadedContentType = contentType;
    return ReferenceUploadResult(
      storageKey: 'lojas/$lojaId/referencia-fundo/00000000-0000-0000-0000-000000000001.png',
      fileName: fileName,
      contentType: contentType,
      sizeBytes: bytes.length,
    );
  }

  @override
  Future<DownloadedReferenceFile?> downloadReferenceBackground({
    required String accessToken,
    required String lojaId,
  }) async {
    if (uploadedBytes == null) return null;
    return DownloadedReferenceFile(
      bytes: uploadedBytes!,
      contentType: uploadedContentType ?? 'image/png',
    );
  }

  @override
  Future<PlantaWorkspace> publishPlanta({
    required String accessToken,
    required String lojaId,
  }) async {
    publishCalls++;
    final current = initialPlanta!;
    final report = PlantaValidator.validate(current.rascunho);
    if (!report.canPublish) {
      throw const PlantaApiException(422, 'Bloqueios topologicos na Planta');
    }
    final nextVersao = current.versaoPlanta + 1;
    final published = PlantaRecord(
      id: current.id,
      lojaId: lojaId,
      nome: current.nome,
      andar: current.andar,
      ordem: current.ordem,
      ativa: true,
      versaoPlanta: nextVersao,
      rascunho: current.rascunho,
      georreferenciamento: current.georreferenciamento,
      referenciaFundo: current.referenciaFundo,
    );
    initialPlanta = published;
    versoes = [
      PlantaVersaoSummary(
        id: 'ver-$nextVersao',
        plantaId: published.id,
        versaoPlanta: nextVersao,
        publicadaEm: '2026-11-28T14:00:00.000Z',
      ),
      ...versoes,
    ].take(5).toList();
    return PlantaWorkspace(planta: published, versoes: versoes);
  }

  @override
  Future<PlantaWorkspace> rollbackToVersion({
    required String accessToken,
    required String lojaId,
    required int versao,
  }) async {
    lastRollbackVersao = versao;
    final current = initialPlanta!;
    final nextVersao = current.versaoPlanta + 1;
    final restored = PlantaRecord(
      id: current.id,
      lojaId: lojaId,
      nome: current.nome,
      andar: current.andar,
      ordem: current.ordem,
      ativa: true,
      versaoPlanta: nextVersao,
      rascunho: current.rascunho,
      georreferenciamento: current.georreferenciamento,
      referenciaFundo: current.referenciaFundo,
    );
    initialPlanta = restored;
    versoes = [
      PlantaVersaoSummary(
        id: 'ver-$nextVersao',
        plantaId: restored.id,
        versaoPlanta: nextVersao,
        publicadaEm: '2026-11-28T14:10:00.000Z',
      ),
      ...versoes,
    ].take(5).toList();
    return PlantaWorkspace(
      planta: restored,
      versoes: versoes,
      retiredAnchorCodes: List.of(retiredAnchorCodes),
    );
  }

  @override
  Future<AnchorDeactivateResult> deactivateAnchor({
    required String accessToken,
    required String lojaId,
    required String anchorId,
  }) async {
    lastDeactivatedAnchorId = anchorId;
    final current = initialPlanta!;
    String? deactivatedCode;
    final updatedBlocks = current.rascunho.blocks.map((block) {
      if (block is AnchorBlock && block.id == anchorId) {
        deactivatedCode = block.codigo;
        return block.copyWith(ativa: false);
      }
      return block;
    }).toList();
    if (deactivatedCode != null && !retiredAnchorCodes.contains(deactivatedCode)) {
      retiredAnchorCodes = [...retiredAnchorCodes, deactivatedCode!];
    }
    final updated = PlantaRecord(
      id: current.id,
      lojaId: lojaId,
      nome: current.nome,
      andar: current.andar,
      ordem: current.ordem,
      ativa: true,
      versaoPlanta: current.versaoPlanta,
      rascunho: current.rascunho.copyWith(blocks: updatedBlocks),
      georreferenciamento: current.georreferenciamento,
      referenciaFundo: current.referenciaFundo,
    );
    initialPlanta = updated;
    return AnchorDeactivateResult(
      planta: updated,
      retiredAnchorCodes: List.of(retiredAnchorCodes),
    );
  }

  @override
  Future<DownloadedReferenceFile> downloadAnchorsPdf({
    required String accessToken,
    required String lojaId,
    List<String>? anchorIds,
  }) async {
    anchorsPdfCalls++;
    return DownloadedReferenceFile(
      bytes: Uint8List.fromList('%PDF-1.3\nancoras'.codeUnits),
      contentType: 'application/pdf',
    );
  }

  @override
  Future<DownloadedReferenceFile> downloadEntryPosterPdf({
    required String accessToken,
    required String lojaId,
  }) async {
    entryPosterPdfCalls++;
    return DownloadedReferenceFile(
      bytes: Uint8List.fromList('%PDF-1.3\ncartaz'.codeUnits),
      contentType: 'application/pdf',
    );
  }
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

  void configureTabletViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> openEditorFromPanel(
    WidgetTester tester,
    _BoundaryPlantaStub plantaStub, {
    ReferenceFilePicker? filePicker,
    FileDownloader? fileDownloader,
  }) async {
    configureTabletViewport(tester);
    final controller = AdminSessionController(
      apiClient: _BoundaryAdminStub(operadorSession, lojas),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: WayfinderTheme.light(),
        home: AdminPanelScreen(
          controller: controller,
          plantaApiClient: plantaStub,
          referenceFilePicker: filePicker,
          fileDownloader: fileDownloader,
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

    await tester.tap(find.byKey(const Key('open-planta-editor-loja-1')));
    await tester.pumpAndSettle();
  }

  testWidgets('executa assistente de corredores paralelos, calibra PNG real em dois pontos no canvas e publica Planta', (tester) async {
    final plantaStub = _BoundaryPlantaStub();
    await openEditorFromPanel(
      tester,
      plantaStub,
      filePicker: () async => PickedReferenceFile(
        fileName: 'planta-real.png',
        contentType: 'image/png',
        bytes: _valid1x1Png,
      ),
    );

    // 1. Fluxo inicial por grade metrica + assistente de N corredores paralelos
    await tester.tap(find.byKey(const Key('wizard-corredores-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wizard-corredores-count')), '2');
    await tester.tap(find.byKey(const Key('wizard-apply-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('C01'), findsWidgets);
    expect(find.textContaining('0 bloqueio'), findsOneWidget);

    // 2. Fluxo alternativo de referencia PNG real + calibracao interativa por regua em 2 pontos no canvas
    await tester.tap(find.byKey(const Key('reference-bg-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ref-pick-file-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('planta-real.png'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ref-start-ruler-btn')));
    await tester.pumpAndSettle();

    final canvasTopLeft = tester.getTopLeft(
      find.byKey(const Key('planta-custom-paint')),
    );
    await tester.tapAt(canvasTopLeft + const Offset(80, 120));
    await tester.pumpAndSettle();
    await tester.tapAt(canvasTopLeft + const Offset(480, 120));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('canvas-ruler-dist-field')),
      '10',
    );
    await tester.tap(find.byKey(const Key('canvas-ruler-confirm-btn')));
    await tester.pumpAndSettle();

    expect(plantaStub.uploadedBytes, _valid1x1Png);
    expect(plantaStub.lastSavedReference?.metrosPorPixel, closeTo(0.025, 1e-6));

    // 3. Publica Planta valida e incrementa versao_planta
    await tester.tap(find.byKey(const Key('planta-publish-btn')));
    await tester.pumpAndSettle();
    expect(plantaStub.publishCalls, 1);
    expect(find.textContaining('versao_planta 1'), findsWidgets);
  });

  testWidgets('paleta fechada, arraste 0,25 m no canvas, inspetor completo de blocos, rotacao 90 graus e remocao', (tester) async {
    const baseDoc = PlantaDocument(
      schemaVersion: 1,
      blocks: [
        WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 15, height: 10),
        OpeningBlock(
          id: 'open-1',
          x: 4,
          y: 0,
          width: 3,
          rotation: 0,
          kind: OpeningKind.entradaPrincipal,
        ),
        GondolaRunBlock(
          id: 'gond-1',
          x: 9,
          y: 2,
          length: 3,
          depth: 1,
          rotation: 0,
          corredor: 'C01',
          modulos: 2,
          lados: GondolaLados.ambos,
        ),
        GondolaRunBlock(
          id: 'gond-tight-a',
          x: 2,
          y: 3,
          length: 4,
          depth: 1,
          rotation: 0,
          corredor: 'C02',
          modulos: 2,
          lados: GondolaLados.ambos,
        ),
        GondolaRunBlock(
          id: 'gond-tight-b',
          x: 2,
          y: 5.25, // corredor de 1,25 m -> alerta ambar nao-bloqueante
          length: 4,
          depth: 1,
          rotation: 0,
          corredor: 'C03',
          modulos: 2,
          lados: GondolaLados.ambos,
        ),
      ],
    );
    final plantaStub = _BoundaryPlantaStub(
      initialPlanta: const PlantaRecord(
        id: 'p1',
        lojaId: 'loja-1',
        nome: 'Terreo',
        andar: 0,
        ordem: 0,
        ativa: true,
        versaoPlanta: 1,
        rascunho: baseDoc,
      ),
    );
    await openEditorFromPanel(tester, plantaStub);

    // Zero Ancoras => bloqueio vermelho impede publicacao, e alerta ambar exibido
    expect(find.textContaining('bloqueio'), findsWidgets);
    expect(find.textContaining('alerta'), findsWidgets);
    expect(
      tester.widget<ElevatedButton>(find.byKey(const Key('planta-publish-btn'))).onPressed,
      isNull,
    );

    // Arrasta gond-1 no canvas (centro em 10.5m, 2.5m => 418px, 130px) em +1,0m X e +0,5m Y (36px, 18px)
    final canvasTopLeft = tester.getTopLeft(
      find.byKey(const Key('planta-custom-paint')),
    );
    await tester.dragFrom(
      canvasTopLeft + const Offset(418, 130),
      const Offset(36, 18),
    );
    await tester.pumpAndSettle();

    // Inspetor exibe gond-1 movida para X=10.0, Y=2.5 e permite editar corredor e modulos
    final xField = tester.widget<TextField>(
      find.byKey(const Key('inspector-x-field')),
    );
    final yField = tester.widget<TextField>(
      find.byKey(const Key('inspector-y-field')),
    );
    expect(xField.controller?.text, '10.0');
    expect(yField.controller?.text, '2.5');
    await tester.enterText(
      find.byKey(const Key('inspector-corredor-field')),
      'C90',
    );
    await tester.enterText(
      find.byKey(const Key('inspector-modulos-field')),
      '4',
    );
    await tester.tap(find.byKey(const Key('inspector-apply-block-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Posicoes Geradas (16)'), findsOneWidget);
    expect(find.textContaining('C90-E01'), findsWidgets);

    // Rotaciona gond-1 em 90 graus
    await tester.tap(find.byKey(const Key('rotate-block-90-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('90°'), findsWidgets);

    // Paleta fechada de 6 blocos: adiciona obstaculo e remove-o pelo inspetor
    for (final blockType in PlantaBlockType.values) {
      expect(find.byKey(Key('palette-add-${blockType.wireName}')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('palette-add-fixture_block')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Blocos (6)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-selected-block-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Blocos (5)'), findsOneWidget);

    // Adiciona Secao sobrepondo gond-tight-a no final da lista e valida z-order no hit-test
    await tester.tap(find.byKey(const Key('palette-add-section')));
    await tester.pumpAndSettle();
    await tester.tapAt(canvasTopLeft + const Offset(184, 166)); // centro de gond-tight-a (4.0m, 3.5m)
    await tester.pumpAndSettle();
    expect(find.textContaining('Inspetor · gond-tight-a'), findsOneWidget);

    // Preenche e depois limpa campo opcional Secao ID no inspetor
    await tester.enterText(find.byKey(const Key('inspector-secao-field')), 'sec-6');
    await tester.tap(find.byKey(const Key('inspector-apply-block-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('inspector-secao-field')), '');
    await tester.tap(find.byKey(const Key('inspector-apply-block-btn')));
    await tester.pumpAndSettle();
    final secaoField = tester.widget<TextField>(
      find.byKey(const Key('inspector-secao-field')),
    );
    expect(secaoField.controller?.text, '');

    // Adiciona Ancora -> desbloqueia publicacao
    await tester.tap(find.byKey(const Key('palette-add-anchor')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ElevatedButton>(find.byKey(const Key('planta-publish-btn'))).onPressed,
      isNotNull,
    );
  });

  testWidgets('confirma remocao de Posicao individual e via 409 ao salvar, valida georref e realiza rollback', (tester) async {
    final doc = PlantaEngine.generateParallelAisles(
      larguraLoja: 14,
      profundidadeLoja: 12,
      quantidadeCorredores: 1,
      modulosPorGondola: 2,
    );
    final firstPos = PlantaEngine.generatePosicoes(doc).first;
    final secondGondolaPos = PlantaEngine.generatePosicoes(doc)
        .firstWhere((p) => p.gondolaId != firstPos.gondolaId);
    final plantaStub = _BoundaryPlantaStub(
      initialPlanta: PlantaRecord(
        id: 'p1',
        lojaId: 'loja-1',
        nome: 'Terreo',
        andar: 0,
        ordem: 0,
        ativa: true,
        versaoPlanta: 4,
        rascunho: doc,
      ),
      initialVersoes: const [
        PlantaVersaoSummary(
          id: 'v4',
          plantaId: 'p1',
          versaoPlanta: 4,
          publicadaEm: '2026-11-28T12:00:00.000Z',
        ),
        PlantaVersaoSummary(
          id: 'v3',
          plantaId: 'p1',
          versaoPlanta: 3,
          publicadaEm: '2026-11-28T11:00:00.000Z',
        ),
      ],
      impactCountByPosicao: {
        firstPos.id: 3,
        secondGondolaPos.id: 2,
      },
    );
    await openEditorFromPanel(tester, plantaStub);

    // 1. Remocao pontual de Posicao com impacto exibido
    await tester.tap(find.byKey(Key('remove-posicao-${firstPos.id}')));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 Produto(s) perderao localizacao'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-remove-posicao-btn')));
    await tester.pumpAndSettle();
    expect(plantaStub.lastConfirmarRemocao, isTrue);

    // 2. Remover uma Gondola inteira e clicar Salvar aciona fluxo 409 com dialogo de impacto
    await tester.tap(find.byKey(Key('select-block-${secondGondolaPos.gondolaId}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-selected-block-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('planta-save-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 Produto(s) perderao localizacao'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-save-removal-btn')));
    await tester.pumpAndSettle();
    expect(plantaStub.lastConfirmarRemocao, isTrue);

    // 3. Validacao e limpeza de georreferenciamento afim
    await tester.enterText(find.byKey(const Key('georef-lat-field')), '999');
    await tester.tap(find.byKey(const Key('georef-apply-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Informe lat [-90, 90]'), findsOneWidget);

    await tester.tap(find.byKey(const Key('georef-clear-btn')));
    await tester.pumpAndSettle();

    // 4. Rollback em 1 clique para versao 3 -> gera versao 5
    await tester.tap(find.byKey(const Key('rollback-versao-3')));
    await tester.pumpAndSettle();
    expect(plantaStub.lastRollbackVersao, 3);
    expect(find.textContaining('versao_planta 5'), findsWidgets);
  });

  testWidgets('calibra folha PDF em 2 pontos, restaura referencia anterior ao cancelar regua e nao falha se descartado em voo', (tester) async {
    int pickCount = 0;
    final pdfBytes = Uint8List.fromList(
      '%PDF-1.4\n1 0 obj<</MediaBox[0 0 1000 700]>>endobj'.codeUnits,
    );
    final plantaStub = _BoundaryPlantaStub();
    await openEditorFromPanel(
      tester,
      plantaStub,
      filePicker: () async {
        pickCount++;
        if (pickCount == 1) {
          return PickedReferenceFile(
            fileName: 'planta-loja.pdf',
            contentType: 'application/pdf',
            bytes: pdfBytes,
          );
        }
        return PickedReferenceFile(
          fileName: 'cancelada.png',
          contentType: 'image/png',
          bytes: _valid1x1Png,
        );
      },
    );

    // 1. Inicia regua com PDF, marca 2 pontos e confirma calibracao
    await tester.tap(find.byKey(const Key('reference-bg-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ref-pick-file-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ref-start-ruler-btn')));
    await tester.pumpAndSettle();

    final canvasTopLeft = tester.getTopLeft(
      find.byKey(const Key('planta-custom-paint')),
    );
    await tester.tapAt(canvasTopLeft + const Offset(80, 120));
    await tester.pumpAndSettle();
    await tester.tapAt(canvasTopLeft + const Offset(480, 120));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('canvas-ruler-confirm-btn')));
    await tester.pumpAndSettle();

    expect(plantaStub.uploadedBytes, pdfBytes);
    expect(plantaStub.uploadedContentType, 'application/pdf');
    expect(find.textContaining('Fundo: planta-loja.pdf'), findsOneWidget);

    // 2. Inicia segunda regua e cancela -> restaura folha PDF anterior sem corromper preview
    await tester.tap(find.byKey(const Key('reference-bg-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ref-pick-file-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ref-start-ruler-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('canvas-ruler-cancel-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Fundo: planta-loja.pdf'), findsOneWidget);

    // 3. Descarta o editor com saveDraft em voo antes da resposta assincrona sem erro de ChangeNotifier
    final saveGate = Completer<void>();
    plantaStub.saveGate = saveGate;
    await tester.tap(find.byKey(const Key('planta-save-btn')));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    saveGate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('aceita sugestao de Ancora em 1 toque, edita tamanho_cm/familia, desativa sem reutilizar codigo e baixa PDFs A4', (tester) async {
    final downloads = <({String fileName, String contentType, Uint8List bytes})>[];
    final initialDoc = const PlantaDocument(
      schemaVersion: 1,
      blocks: [
        WalkableBoundaryBlock(
          id: 'wb-1',
          x: 0,
          y: 0,
          width: 16,
          height: 12,
          label: 'Salao',
        ),
        OpeningBlock(
          id: 'open-main',
          x: 6,
          y: 0,
          width: 3,
          rotation: 0,
          kind: OpeningKind.entradaPrincipal,
        ),
        GondolaRunBlock(
          id: 'gond-1',
          x: 4,
          y: 3,
          length: 6,
          depth: 1,
          rotation: 0,
          corredor: 'C01',
          modulos: 4,
          lados: GondolaLados.ambos,
        ),
        AnchorBlock(
          id: 'anc-1',
          codigo: 'ANC-01',
          x: 7,
          y: 1.5,
          rotation: 0,
          ativa: true,
        ),
      ],
    );
    final plantaStub = _BoundaryPlantaStub(
      initialPlanta: PlantaRecord(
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

    await openEditorFromPanel(
      tester,
      plantaStub,
      fileDownloader: ({
        required String fileName,
        required String contentType,
        required Uint8List bytes,
      }) async {
        downloads.add((
          fileName: fileName,
          contentType: contentType,
          bytes: bytes,
        ));
      },
    );

    // Banner educativo de sugestoes aparece e explica que sao opcionais e nao bloqueiam publicacao.
    expect(find.byKey(const Key('anchor-suggestions-banner')), findsOneWidget);
    expect(find.textContaining('opcionais'), findsOneWidget);
    expect(find.textContaining('nao bloqueiam publicacao'), findsOneWidget);
    final expectedSuggestions = PlantaEngine.suggestAnchors(initialDoc);
    expect(expectedSuggestions, isNotEmpty);

    // 1 toque na primeira sugestao no canvas cria Ancora no ponto sugerido.
    final firstSuggestion = expectedSuggestions.first;
    final canvasTopLeft = tester.getTopLeft(
      find.byKey(const Key('planta-custom-paint')),
    );
    final suggestionOffset = Offset(
      40.0 + firstSuggestion.x * 36.0,
      40.0 + firstSuggestion.y * 36.0,
    );
    await tester.tapAt(canvasTopLeft + suggestionOffset);
    await tester.pumpAndSettle();

    // Inspetor abre a nova Ancora criada (ex.: ANC-02) com tamanho_cm e familia editaveis.
    expect(find.byKey(const Key('inspector-tamanho-cm-field')), findsOneWidget);
    expect(find.byKey(const Key('inspector-familia-dropdown')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('inspector-tamanho-cm-field')),
      '15',
    );
    await tester.tap(find.byKey(const Key('inspector-apply-block-btn')));
    await tester.pumpAndSettle();

    // Desativar Ancora selecionada via botao proprio sem reutilizar codigo.
    await tester.tap(find.byKey(const Key('deactivate-anchor-btn')));
    await tester.pumpAndSettle();
    expect(plantaStub.lastDeactivatedAnchorId, isNotNull);
    expect(plantaStub.retiredAnchorCodes, contains('ANC-02'));

    // Download de PDF das Ancoras e do Cartaz de Entrada.
    await tester.tap(find.byKey(const Key('download-ancoras-pdf-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('download-cartaz-entrada-btn')));
    await tester.pumpAndSettle();

    expect(plantaStub.anchorsPdfCalls, 1);
    expect(plantaStub.entryPosterPdfCalls, 1);
    expect(downloads.length, 2);
    expect(downloads[0].contentType, 'application/pdf');
    expect(downloads[0].fileName, endsWith('.pdf'));
    expect(downloads[1].contentType, 'application/pdf');
    expect(downloads[1].fileName, endsWith('.pdf'));
  });
}
