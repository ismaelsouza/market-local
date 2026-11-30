import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wayfinder_app/admin/admin_api_client.dart';
import 'package:wayfinder_app/admin/admin_models.dart';
import 'package:wayfinder_app/admin/admin_panel_screen.dart';
import 'package:wayfinder_app/admin/admin_session_controller.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_api_client.dart';
import 'package:wayfinder_app/alocacoes/alocacoes_models.dart';
import 'package:wayfinder_app/design_system/wayfinder_theme.dart';
import 'package:wayfinder_app/planta_editor/reference_file_picker.dart';

class _AlocacoesAdminStub implements AdminApiClient {
  _AlocacoesAdminStub(this.session, this.lojas);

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

class _BoundaryAlocacoesStub implements AlocacoesApiClient {
  int _versaoCatalogo = 1;
  final int _versaoPlanta = 2;
  bool _cafeDisponivel = true;
  final List<AlocacaoRecord> _alocacoes = [];

  final List<PosicaoResumo> _posicoes = const [
    PosicaoResumo(
      id: 'gond-1:esquerda:1',
      codigo: 'C01-E01',
      corredor: 'C01',
      lado: 'esquerda',
    ),
    PosicaoResumo(
      id: 'gond-1:direita:1',
      codigo: 'C01-D01',
      corredor: 'C01',
      lado: 'direita',
    ),
  ];

  List<CatalogoVersaoSummary> get _versoes => [
        for (int v = _versaoCatalogo; v >= 1 && v > _versaoCatalogo - 5; v--)
          CatalogoVersaoSummary(
            id: 'cv-$v',
            lojaId: 'loja-1',
            versaoCatalogo: v,
            publicadaEm: '2026-11-29T08:00:00.000Z',
          ),
      ];

  LojaCatalogoWorkspace _workspace() {
    return LojaCatalogoWorkspace(
      lojaId: 'loja-1',
      versaoCatalogo: _versaoCatalogo,
      versaoPlanta: _versaoPlanta,
      posicoes: _posicoes,
      produtos: [
        LojaProdutoCatalogo(
          id: 'prod-1',
          redeId: 'rede-1',
          codigoInterno: 'COD-01',
          nome: 'Cafe Torrado 500g',
          marca: 'Pilao',
          categoria: 'Mercearia',
          eans: const ['7891000100103'],
          disponivelNaLoja: _cafeDisponivel,
          alocacoes: List.of(_alocacoes),
        ),
      ],
      versoes: _versoes,
    );
  }

  @override
  Future<LojaCatalogoWorkspace> getLojaCatalogo({
    required String accessToken,
    required String lojaId,
    String? query,
  }) async =>
      _workspace();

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
  }) async {
    _cafeDisponivel = disponivel;
    _versaoCatalogo++;
    return DisponibilidadeUpdateOutcome(
      lojaId: lojaId,
      produtoId: produtoId,
      disponivelNaLoja: _cafeDisponivel,
      versaoCatalogo: _versaoCatalogo,
      versaoPlanta: _versaoPlanta,
      versoes: _versoes,
    );
  }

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
    final pos = _posicoes.firstWhere((p) => p.id == posicaoId);
    final record = AlocacaoRecord(
      id: 'aloc-${_alocacoes.length + 1}',
      plantaId: 'p1',
      posicaoId: pos.id,
      posicaoCodigo: pos.codigo,
      corredor: pos.corredor,
      lado: pos.lado,
      produtoId: produtoId,
      tipo: tipo,
      dica: dica,
    );
    _alocacoes.add(record);
    return UpsertAlocacaoOutcome(
      alocacao: record,
      versaoCatalogo: _versaoCatalogo,
      versaoPlanta: _versaoPlanta,
      versoes: _versoes,
    );
  }

  @override
  Future<UpsertAlocacaoOutcome> updateAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
    required AlocacaoTipo tipo,
    String? dica,
  }) async =>
      throw UnimplementedError();

  @override
  Future<DeleteAlocacaoOutcome> deleteAlocacao({
    required String accessToken,
    required String lojaId,
    required String alocacaoId,
  }) async {
    _alocacoes.removeWhere((a) => a.id == alocacaoId);
    _versaoCatalogo++;
    return DeleteAlocacaoOutcome(
      deletedId: alocacaoId,
      versaoCatalogo: _versaoCatalogo,
      versaoPlanta: _versaoPlanta,
      versoes: _versoes,
    );
  }

  @override
  Future<AlocacaoDownloadedFile> downloadCsvTemplate({
    required String accessToken,
    required String lojaId,
  }) async {
    return AlocacaoDownloadedFile(
      bytes: Uint8List.fromList(
        utf8.encode('codigo_interno,disponivel,posicao_codigo,tipo,dica\n'),
      ),
      contentType: 'text/csv; charset=utf-8',
    );
  }

  @override
  Future<AlocacaoCsvPreviewResult> previewCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  }) async {
    if (csvContent.contains('C99-X99')) {
      return const AlocacaoCsvPreviewResult(
        totalRows: 1,
        validCount: 0,
        errorCount: 1,
        errors: [
          AlocacaoCsvLineError(
            line: 2,
            reason: "Posicao 'C99-X99' nao existe na Planta ativa desta Loja",
          ),
        ],
      );
    }
    return const AlocacaoCsvPreviewResult(
      totalRows: 1,
      validCount: 1,
      errorCount: 0,
      errors: [],
    );
  }

  @override
  Future<AlocacaoCsvConfirmResult> confirmCsv({
    required String accessToken,
    required String lojaId,
    required String csvContent,
  }) async {
    _versaoCatalogo++;
    _alocacoes.add(
      const AlocacaoRecord(
        id: 'aloc-csv-1',
        plantaId: 'p1',
        posicaoId: 'gond-1:direita:1',
        posicaoCodigo: 'C01-D01',
        corredor: 'C01',
        lado: 'direita',
        produtoId: 'prod-1',
        tipo: AlocacaoTipo.secundaria,
        dica: 'ponta do corredor',
      ),
    );
    return AlocacaoCsvConfirmResult(
      importedCount: 1,
      versaoCatalogo: _versaoCatalogo,
      versaoPlanta: _versaoPlanta,
      versoes: _versoes,
    );
  }

  @override
  Future<LojaCatalogoWorkspace> rollbackCatalogo({
    required String accessToken,
    required String lojaId,
    required int versao,
  }) async {
    _versaoCatalogo++;
    return _workspace();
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

  testWidgets('gerencia disponibilidade por Loja, Alocacoes N:N, CSV com erro de Posicao e rollback de versao_catalogo', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final downloads = <({String fileName, String contentType, Uint8List bytes})>[];
    final stub = _BoundaryAlocacoesStub();
    final sessionCtrl = AdminSessionController(
      apiClient: _AlocacoesAdminStub(operadorSession, lojas),
    );

    int pickCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: WayfinderTheme.light(),
        home: AdminPanelScreen(
          controller: sessionCtrl,
          alocacoesApiClient: stub,
          acceptedFilePicker: ({required String accept}) async {
            pickCount++;
            final content = pickCount == 1
                ? 'codigo_interno,disponivel,posicao_codigo,tipo,dica\nCOD-01,true,C99-X99,principal,erro\n'
                : 'codigo_interno,disponivel,posicao_codigo,tipo,dica\nCOD-01,true,C01-D01,secundaria,ponta do corredor\n';
            return PickedReferenceFile(
              fileName: 'alocacoes.csv',
              contentType: 'text/csv',
              bytes: Uint8List.fromList(utf8.encode(content)),
            );
          },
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

    await tester.tap(find.byKey(const Key('open-alocacoes-loja-1')));
    await tester.pumpAndSettle();

    expect(find.text('versao_catalogo 1'), findsOneWidget);
    expect(find.text('versao_planta 2'), findsOneWidget);

    // 1. Toggle disponibilidade da Loja incrementa versao_catalogo para 2 mantendo versao_planta 2
    await tester.tap(find.byKey(const Key('alocacao-disponivel-switch')));
    await tester.pumpAndSettle();
    expect(find.text('versao_catalogo 2'), findsOneWidget);
    expect(find.text('versao_planta 2'), findsOneWidget);

    // 2. Adiciona Alocacao principal com dica
    await tester.enterText(
      find.byKey(const Key('alocacao-dica-field')),
      'altura dos olhos',
    );
    await tester.tap(find.byKey(const Key('alocacao-save-btn')));
    await tester.pumpAndSettle();
    expect(find.text('C01-E01 (Principal) · altura dos olhos'), findsOneWidget);
    expect(find.text('versao_catalogo 3'), findsOneWidget);

    // 3. Remove Alocacao criada -> versao_catalogo 4
    await tester.tap(find.byKey(const Key('alocacao-delete-aloc-1')));
    await tester.pumpAndSettle();
    expect(find.text('versao_catalogo 4'), findsOneWidget);

    // 4. CSV modelo + pre-visualizacao invalida bloqueia confirmar
    await tester.tap(find.byKey(const Key('alocacao-csv-modelo-btn')));
    await tester.pumpAndSettle();
    expect(downloads.single.fileName, endsWith('.csv'));

    await tester.tap(find.byKey(const Key('alocacao-csv-pick-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('alocacao-csv-preview-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Linha 2: Posicao'), findsOneWidget);
    final blockedBtn = tester.widget<ElevatedButton>(
      find.byKey(const Key('alocacao-csv-confirm-btn')),
    );
    expect(blockedBtn.onPressed, isNull);

    // 5. CSV valido e confirmacao -> versao_catalogo 5, rollback para v2 -> versao_catalogo 6
    await tester.tap(find.byKey(const Key('alocacao-csv-pick-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('alocacao-csv-preview-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('alocacao-csv-confirm-btn')));
    await tester.pumpAndSettle();
    expect(find.text('versao_catalogo 5'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('catalogo-rollback-versao-2')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalogo-rollback-versao-2')));
    await tester.pumpAndSettle();
    expect(
      find.text('Rollback do catalogo para v2 concluido (versao_catalogo 6).'),
      findsOneWidget,
    );
    expect(find.text('versao_catalogo 6'), findsOneWidget);
  });
}
