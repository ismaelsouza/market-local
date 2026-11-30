import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/buyer/buyer_search_screen.dart';
import 'package:wayfinder_app/design_system/widgets/posicao_signage_pill.dart';
import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';
import 'package:wayfinder_app/offline/store_local_repository.dart';

class _FallbackSyncApiStub implements BuyerSyncApiClient {
  bool offline = false;
  final Set<String> serverProcessedKeys = {};
  final List<List<OutboxEventRecord>> serverBatches = [];

  @override
  Future<List<PublicStoreSummary>> listStores({
    double? lat,
    double? lon,
    String? query,
  }) async =>
      const [];

  @override
  Future<StoreManifest> getManifest({required String lojaId}) async =>
      StoreManifest(
        lojaId: lojaId,
        redeId: 'rede-1',
        redeNome: 'Rede Horizonte',
        redeSlug: 'rede-horizonte',
        lojaCodigo: 'LJ-01',
        lojaNome: 'Centro',
        versaoPlanta: 1,
        versaoCatalogo: 1,
        hashPlanta: 'h_fb'.padRight(64, '0'),
        updatedAt: '2026-11-30T03:00:00.000Z',
      );

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async =>
      PlantaSnapshotPayload(
        lojaId: lojaId,
        redeId: 'rede-1',
        versaoPlanta: 1,
        hashPlanta: 'h_fb'.padRight(64, '0'),
        documento: const PlantaDocument(
          schemaVersion: 1,
          blocks: [
            WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 16, height: 12),
            SectionBlock(
              id: 'sec-lat',
              x: 10,
              y: 2,
              width: 4,
              height: 6,
              nome: 'Laticínios',
            ),
          ],
        ),
        posicoes: const [],
      );

  @override
  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({
    required String lojaId,
  }) async =>
      CatalogoSnapshotPayload(
        lojaId: lojaId,
        redeId: 'rede-1',
        versaoCatalogo: 1,
        versaoPlanta: 1,
        produtos: const [
          BuyerProduto(
            id: 'prod-iogurte',
            codigoInterno: 'COD-IOG',
            nome: 'Iogurte Grego Natural',
            categoria: 'Laticínios',
            alocacoes: [],
          ),
          BuyerProduto(
            id: 'prod-paprica',
            codigoInterno: 'COD-PAP',
            nome: 'Páprica Defumada Artesanal',
            categoria: 'Especiarias',
            alocacoes: [],
          ),
          BuyerProduto(
            id: 'prod-pimenta',
            codigoInterno: 'COD-PIM',
            nome: 'Pimenta do Reino 40g',
            categoria: 'Especiarias',
            alocacoes: [
              BuyerAlocacao(
                id: 'aloc-pim',
                posicaoId: 'g1:esq:1',
                posicaoCodigo: 'C03-E01',
                corredor: 'C03',
                lado: 'esquerda',
                secaoNome: 'Especiarias',
                tipo: AlocacaoTipo.principal,
              ),
            ],
          ),
        ],
      );

  @override
  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  }) async {
    throw Exception('sem foto');
  }

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async {
    if (offline) {
      throw Exception('sem internet');
    }
    serverBatches.add(List.of(events));
    var accepted = 0;
    var duplicates = 0;
    for (final e in events) {
      if (serverProcessedKeys.add(e.idempotencyKey)) {
        accepted++;
      } else {
        duplicates++;
      }
    }
    return OutboxFlushOutcome(
      accepted: accepted,
      duplicates: duplicates,
      rejected: 0,
      processedKeys: [for (final e in events) e.idempotencyKey],
    );
  }
}

void main() {
  testWidgets('Fallback de Produto sem Alocacao guia ate secao mapeada, lista similares e envia demanda via outbox offline', (tester) async {
    final repo = StoreLocalRepository.inMemory();
    addTearDown(repo.close);
    final api = _FallbackSyncApiStub();

    final outcome = await repo.syncStore(lojaId: 'loja-1', apiClient: api);

    await tester.pumpWidget(
      MaterialApp(
        home: BuyerSearchScreen(
          storeOutcome: outcome,
          repository: repo,
          apiClient: api,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Caso A: Iogurte Grego sem Alocacao, mas com secao "Laticinios" mapeada na Planta
    expect(find.byKey(const Key('buyer-section-shortcut-prod-iogurte')), findsOneWidget);
    expect(find.textContaining('Ir ate a secao Laticínios'), findsOneWidget);

    await tester.tap(find.byKey(const Key('buyer-section-shortcut-prod-iogurte')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('buyer-section-guidance-sheet')), findsOneWidget);
    expect(find.textContaining('Posicao exata nao cadastrada'), findsOneWidget);
    Navigator.of(
      tester.element(find.byKey(const Key('buyer-section-guidance-sheet'))),
    ).pop();
    await tester.pumpAndSettle();

    // Caso B: Paprica sem Alocacao e sem secao mapeada, com similar Pimenta mapeado na mesma categoria
    expect(find.textContaining('Pimenta do Reino 40g'), findsWidgets);
    expect(find.byType(PosicaoSignagePill), findsWidgets);
    expect(find.byKey(const Key('buyer-notify-store-prod-paprica')), findsOneWidget);

    // Toca "Avisar a loja para mapear" estando OFFLINE -> grava no SQLite outbox sem duplicar
    api.offline = true;
    await tester.ensureVisible(
      find.byKey(const Key('buyer-notify-store-prod-paprica')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buyer-notify-store-prod-paprica')));
    await tester.pumpAndSettle();

    final pendingOffline = await repo.listPendingOutboxEvents(lojaId: 'loja-1');
    expect(
      pendingOffline.where((e) => e.tipo == OutboxEventType.avisarLojaMapear),
      hasLength(1),
    );

    // Reconecta e sincroniza fila offline pelas Configuracoes
    api.offline = false;
    await tester.tap(find.byKey(const Key('buyer-settings-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buyer-flush-outbox-btn')));
    await tester.pumpAndSettle();

    expect(await repo.listPendingOutboxEvents(lojaId: 'loja-1'), isEmpty);
    expect(
      api.serverProcessedKeys,
      contains('avisar:loja-1:prod-paprica'),
    );
  });
}
