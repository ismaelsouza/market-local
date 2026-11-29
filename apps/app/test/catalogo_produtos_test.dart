import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wayfinder_app/admin/admin_api_client.dart';
import 'package:wayfinder_app/admin/admin_models.dart';
import 'package:wayfinder_app/admin/admin_panel_screen.dart';
import 'package:wayfinder_app/admin/admin_session_controller.dart';
import 'package:wayfinder_app/catalogo/catalogo_api_client.dart';
import 'package:wayfinder_app/catalogo/catalogo_models.dart';
import 'package:wayfinder_app/design_system/wayfinder_theme.dart';
import 'package:wayfinder_app/planta_editor/reference_file_picker.dart';

class _CatalogoAdminStub implements AdminApiClient {
  _CatalogoAdminStub(this.session, this.lojas);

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

class _BoundaryCatalogoStub implements CatalogoApiClient {
  final List<ProdutoCatalogo> _items = [
    const ProdutoCatalogo(
      id: 'prod-preservado',
      redeId: 'rede-1',
      codigoInterno: 'PRESERVADO-99',
      nome: 'Produto Anterior Preservado',
      marca: 'Marca Antiga',
      categoria: 'Mercearia',
      eans: ['7891111111111'],
      sinonimos: ['antigo'],
    ),
  ];

  int photoUploads = 0;

  @override
  Future<List<ProdutoCatalogo>> listProdutos({
    required String accessToken,
    String? query,
  }) async {
    final q = query?.trim().toLowerCase() ?? '';
    if (q.isEmpty) return List.of(_items);
    return _items
        .where(
          (p) =>
              p.nome.toLowerCase().contains(q) ||
              p.codigoInterno.toLowerCase().contains(q) ||
              p.sinonimos.any((s) => s.toLowerCase().contains(q)),
        )
        .toList();
  }

  @override
  Future<ProdutoCatalogo> createProduto({
    required String accessToken,
    required ProdutoDraftInput draft,
  }) async {
    if (_items.any((p) => p.codigoInterno == draft.codigoInterno)) {
      throw const CatalogoApiException(
        409,
        'Ja existe Produto com este codigo_interno na Rede.',
        code: 'DUPLICATE_CODIGO_INTERNO',
      );
    }
    final created = ProdutoCatalogo(
      id: 'prod-${_items.length + 1}',
      redeId: 'rede-1',
      codigoInterno: draft.codigoInterno,
      nome: draft.nome,
      marca: draft.marca,
      categoria: draft.categoria,
      eans: draft.eans,
      sinonimos: draft.sinonimos,
      disponivel: draft.disponivel,
    );
    _items.add(created);
    return created;
  }

  @override
  Future<ProdutoCatalogo> updateProduto({
    required String accessToken,
    required String produtoId,
    required ProdutoDraftInput draft,
  }) async {
    final idx = _items.indexWhere((p) => p.id == produtoId);
    final existing = _items[idx];
    final updated = ProdutoCatalogo(
      id: existing.id,
      redeId: existing.redeId,
      codigoInterno: draft.codigoInterno,
      nome: draft.nome,
      marca: draft.marca,
      categoria: draft.categoria,
      eans: draft.eans,
      sinonimos: draft.sinonimos,
      fotoUrl: existing.fotoUrl,
      miniaturaUrl: existing.miniaturaUrl,
      disponivel: draft.disponivel,
    );
    _items[idx] = updated;
    return updated;
  }

  @override
  Future<ProdutoCatalogo> uploadFoto({
    required String accessToken,
    required String produtoId,
    required String fileName,
    required String contentType,
    required Uint8List bytes,
  }) async {
    photoUploads++;
    final idx = _items.indexWhere((p) => p.id == produtoId);
    final existing = _items[idx];
    final updated = ProdutoCatalogo(
      id: existing.id,
      redeId: existing.redeId,
      codigoInterno: existing.codigoInterno,
      nome: existing.nome,
      marca: existing.marca,
      categoria: existing.categoria,
      eans: existing.eans,
      sinonimos: existing.sinonimos,
      fotoUrl: '/catalogo/produtos/$produtoId/foto/original',
      miniaturaUrl: '/catalogo/produtos/$produtoId/foto/miniatura',
      disponivel: existing.disponivel,
    );
    _items[idx] = updated;
    return updated;
  }

  @override
  Future<CatalogoDownloadedFile> downloadCsvTemplate({
    required String accessToken,
  }) async {
    return CatalogoDownloadedFile(
      bytes: Uint8List.fromList(
        utf8.encode('codigo_interno,nome,marca,categoria,eans,sinonimos\n'),
      ),
      contentType: 'text/csv; charset=utf-8',
    );
  }

  @override
  Future<CsvPreviewResult> previewCsv({
    required String accessToken,
    required String csvContent,
  }) async {
    if (csvContent.contains('LINHA_INVALIDA')) {
      return const CsvPreviewResult(
        totalRows: 2,
        validCount: 1,
        errorCount: 1,
        errors: [
          CsvLineError(line: 3, reason: 'codigo_interno obrigatorio'),
        ],
        previewRows: [
          CsvPreviewRowItem(
            line: 2,
            codigoInterno: 'COD-10',
            nome: 'Arroz 5kg',
          ),
        ],
      );
    }
    return const CsvPreviewResult(
      totalRows: 1,
      validCount: 1,
      errorCount: 0,
      errors: [],
      previewRows: [
        CsvPreviewRowItem(
          line: 2,
          codigoInterno: 'COD-20',
          nome: 'Feijao Carioca 1kg',
          marca: 'Camil',
          categoria: 'Graos',
          eans: ['7896006700019'],
          sinonimos: ['feijao claro'],
        ),
      ],
    );
  }

  @override
  Future<CsvConfirmResult> confirmCsv({
    required String accessToken,
    required String csvContent,
  }) async {
    final idx = _items.indexWhere((p) => p.codigoInterno == 'COD-20');
    if (idx == -1) {
      _items.add(
        const ProdutoCatalogo(
          id: 'prod-csv-20',
          redeId: 'rede-1',
          codigoInterno: 'COD-20',
          nome: 'Feijao Carioca 1kg',
          marca: 'Camil',
          categoria: 'Graos',
          eans: ['7896006700019'],
          sinonimos: ['feijao claro'],
        ),
      );
      return const CsvConfirmResult(
        importedCount: 1,
        createdCount: 1,
        updatedCount: 0,
      );
    }
    return const CsvConfirmResult(
      importedCount: 1,
      createdCount: 0,
      updatedCount: 1,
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

  testWidgets('mantem Produto, sobe foto S3/WebP, baixa modelo CSV, exibe erros linha a linha e confirma upsert preservando ausentes', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final downloads = <({String fileName, String contentType, Uint8List bytes})>[];
    final catalogoStub = _BoundaryCatalogoStub();
    final sessionCtrl = AdminSessionController(
      apiClient: _CatalogoAdminStub(operadorSession, lojas),
    );

    String nextAccept = '';
    int csvPickStep = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: WayfinderTheme.light(),
        home: AdminPanelScreen(
          controller: sessionCtrl,
          catalogoApiClient: catalogoStub,
          acceptedFilePicker: ({required String accept}) async {
            nextAccept = accept;
            if (accept.contains('csv')) {
              csvPickStep++;
              final content = csvPickStep == 1
                  ? 'codigo_interno,nome\nCOD-10,Arroz 5kg\n,LINHA_INVALIDA\n'
                  : 'codigo_interno,nome\nCOD-20,Feijao Carioca 1kg\n';
              return PickedReferenceFile(
                fileName: 'catalogo.csv',
                contentType: 'text/csv',
                bytes: Uint8List.fromList(utf8.encode(content)),
              );
            }
            return PickedReferenceFile(
              fileName: 'produto.png',
              contentType: 'image/png',
              bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]),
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

    await tester.tap(find.byKey(const Key('open-catalogo-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('PRESERVADO-99'), findsOneWidget);

    // 1. Cria novo Produto
    await tester.enterText(find.byKey(const Key('catalogo-codigo-field')), 'COD-002');
    await tester.enterText(find.byKey(const Key('catalogo-nome-field')), 'Cafe 500g');
    await tester.enterText(find.byKey(const Key('catalogo-marca-field')), 'Pilao');
    await tester.enterText(find.byKey(const Key('catalogo-categoria-field')), 'Mercearia');
    await tester.enterText(
      find.byKey(const Key('catalogo-eans-field')),
      '7891000100103, 7891000100110',
    );
    await tester.enterText(
      find.byKey(const Key('catalogo-sinonimos-field')),
      'cafe tradicional, cafe em po',
    );
    await tester.tap(find.byKey(const Key('catalogo-save-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('COD-002'), findsWidgets);

    // 2. Upload de foto do Produto selecionado
    await tester.tap(find.byKey(const Key('catalogo-upload-foto-btn')));
    await tester.pumpAndSettle();
    expect(nextAccept, contains('image/'));
    expect(catalogoStub.photoUploads, 1);
    expect(find.textContaining('Miniatura WebP ativa'), findsOneWidget);

    // 3. Baixar planilha CSV modelo
    await tester.tap(find.byKey(const Key('catalogo-csv-modelo-btn')));
    await tester.pumpAndSettle();
    expect(downloads.single.fileName, endsWith('.csv'));
    expect(downloads.single.contentType, contains('text/csv'));

    // 4. Pre-visualizar CSV com erro linha a linha
    await tester.tap(find.byKey(const Key('catalogo-csv-pick-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalogo-csv-preview-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Linha 3: codigo_interno obrigatorio'), findsOneWidget);
    final confirmBtnBlocked = tester.widget<ElevatedButton>(
      find.byKey(const Key('catalogo-csv-confirm-btn')),
    );
    expect(confirmBtnBlocked.onPressed, isNull);

    // 5. Pre-visualizar CSV valido e confirmar upsert preservando ausentes
    await tester.tap(find.byKey(const Key('catalogo-csv-pick-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalogo-csv-preview-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('catalogo-csv-confirm-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('COD-20'), findsWidgets);
    expect(find.textContaining('PRESERVADO-99'), findsOneWidget);
  });
}
