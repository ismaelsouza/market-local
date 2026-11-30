import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/buyer/location_provider.dart';
import 'package:wayfinder_app/design_system/widgets/posicao_signage_pill.dart';
import 'package:wayfinder_app/design_system/widgets/rede_loja_badge.dart';
import 'package:wayfinder_app/main.dart';
import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';
import 'package:wayfinder_app/offline/store_local_repository.dart';

// PNG 1x1 transparente valido para testar renderizacao de miniatura sob demanda.
final Uint8List _valid1x1Png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _BuyerFlowApiStub implements BuyerSyncApiClient {
  bool offline = false;
  bool failMedia = false;

  final List<PublicStoreSummary> stores = const [
    PublicStoreSummary(
      lojaId: '11111111-1111-4111-8111-111111111111',
      redeId: 'rede-1',
      redeNome: 'Rede Horizonte',
      redeSlug: 'rede-horizonte',
      lojaCodigo: 'LJ-01',
      lojaNome: 'Horizonte Centro',
      latitude: -23.55052,
      longitude: -46.633308,
      versaoPlanta: 3,
      versaoCatalogo: 2,
      distanceMeters: 15.0,
    ),
    PublicStoreSummary(
      lojaId: '22222222-2222-4222-8222-222222222222',
      redeId: 'rede-1',
      redeNome: 'Rede Horizonte',
      redeSlug: 'rede-horizonte',
      lojaCodigo: 'LJ-02',
      lojaNome: 'Horizonte Jardins',
      latitude: -23.568,
      longitude: -46.662,
      versaoPlanta: 1,
      versaoCatalogo: 1,
      distanceMeters: 3400.0,
    ),
  ];

  @override
  Future<List<PublicStoreSummary>> listStores({
    double? lat,
    double? lon,
    String? query,
  }) async {
    if (offline) throw Exception('Sem conexao');
    if (query == null || query.trim().isEmpty) return stores;
    final lower = query.toLowerCase();
    return stores
        .where(
          (s) =>
              s.lojaNome.toLowerCase().contains(lower) ||
              s.lojaCodigo.toLowerCase().contains(lower),
        )
        .toList();
  }

  @override
  Future<StoreManifest> getManifest({required String lojaId}) async {
    if (offline) {
      throw TimeoutException('Manifesto expirou em 3s');
    }
    final summary = stores.firstWhere((s) => s.lojaId == lojaId);
    return StoreManifest(
      lojaId: summary.lojaId,
      redeId: summary.redeId,
      redeNome: summary.redeNome,
      redeSlug: summary.redeSlug,
      lojaCodigo: summary.lojaCodigo,
      lojaNome: summary.lojaNome,
      latitude: summary.latitude,
      longitude: summary.longitude,
      versaoPlanta: summary.versaoPlanta,
      versaoCatalogo: summary.versaoCatalogo,
      hashPlanta: 'h_${summary.lojaCodigo}_v${summary.versaoPlanta}'.padRight(64, '0'),
      updatedAt: '2026-11-30T02:00:00.000Z',
    );
  }

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async {
    if (offline) throw Exception('Sem conexao');
    final summary = stores.firstWhere((s) => s.lojaId == lojaId);
    return PlantaSnapshotPayload(
      lojaId: lojaId,
      redeId: summary.redeId,
      versaoPlanta: summary.versaoPlanta,
      hashPlanta: 'h_${summary.lojaCodigo}_v${summary.versaoPlanta}'.padRight(64, '0'),
      documento: const PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(
            id: 'wb-1',
            x: 0,
            y: 0,
            width: 14,
            height: 12,
          ),
        ],
      ),
      posicoes: const [
        PublicPosicao(
          id: 'gond-1:esquerda:1',
          gondolaId: 'gond-1',
          codigo: 'C01-E01',
          corredor: 'C01',
          lado: 'esquerda',
          secaoId: 'sec-1',
          secaoNome: 'Mercearia',
          x: 3,
          y: 3.5,
          paradaX: 2.5,
          paradaY: 3.5,
        ),
      ],
    );
  }

  @override
  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({
    required String lojaId,
  }) async {
    if (offline) throw Exception('Sem conexao');
    return CatalogoSnapshotPayload(
      lojaId: lojaId,
      redeId: 'rede-1',
      versaoCatalogo: 2,
      versaoPlanta: 3,
      produtos: [
        BuyerProduto(
          id: 'prod-cafe',
          codigoInterno: 'COD-01',
          nome: 'Café Torrado Especial 500g',
          marca: 'Pilão',
          categoria: 'Mercearia',
          sinonimos: const ['cafe em po'],
          eans: const ['7891000100103'],
          fotoUrl: '/stores/$lojaId/produtos/prod-cafe/foto/original',
          miniaturaUrl: '/stores/$lojaId/produtos/prod-cafe/foto/miniatura',
          alocacoes: const [
            BuyerAlocacao(
              id: 'aloc-1',
              posicaoId: 'gond-1:esquerda:1',
              posicaoCodigo: 'C01-E01',
              corredor: 'C01',
              lado: 'esquerda',
              secaoId: 'sec-1',
              secaoNome: 'Mercearia',
              tipo: AlocacaoTipo.principal,
              dica: 'altura dos olhos',
            ),
          ],
        ),
        const BuyerProduto(
          id: 'prod-acucar',
          codigoInterno: 'COD-02',
          nome: 'Açúcar Refinado 1kg',
          marca: 'União',
          categoria: 'Matinais',
          sinonimos: ['acucar branco'],
          eans: ['7891910000197'],
          alocacoes: [
            BuyerAlocacao(
              id: 'aloc-2',
              posicaoId: 'gond-1:direita:2',
              posicaoCodigo: 'C02-D02',
              corredor: 'C02',
              lado: 'direita',
              secaoId: 'sec-2',
              secaoNome: 'Matinais',
              tipo: AlocacaoTipo.principal,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  }) async {
    if (failMedia || offline) {
      throw Exception('Midia indisponivel offline');
    }
    return (bytes: _valid1x1Png, contentType: 'image/png');
  }

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async {
    if (offline) {
      throw Exception('Sem conexao');
    }
    return OutboxFlushOutcome(
      accepted: events.length,
      duplicates: 0,
      rejected: 0,
      processedKeys: [for (final e in events) e.idempotencyKey],
    );
  }
}

void main() {
  testWidgets('Comprador entra sem login por GPS ou QR, abre cache offline em falha e busca com tolerancia a acentos e EAN', (tester) async {
    final repo = StoreLocalRepository.inMemory();
    addTearDown(repo.close);
    final api = _BuyerFlowApiStub();

    await tester.pumpWidget(
      WayfinderApp(
        buyerApiClient: api,
        storeRepository: repo,
        locationProvider: () async => const GeoCoordinates(
          latitude: -23.5505,
          longitude: -46.6333,
        ),
        qrCodeScanner: (_) async =>
            'wayfinder://loja/11111111-1111-4111-8111-111111111111?rede=rede-horizonte&codigo=LJ-01',
        barcodeScanner: (_) async => '7891910000197',
      ),
    );

    // 1. Entrada do Comprador sem tela de login
    await tester.tap(find.byKey(const Key('open-buyer-flow-btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Horizonte Centro'), findsWidgets);
    expect(find.byKey(const Key('buyer-gps-suggestion-card')), findsOneWidget);

    // 2. Selecao via QR Code de entrada abre imediatamente a busca
    await tester.tap(find.byKey(const Key('buyer-scan-qr-btn')));
    await tester.pumpAndSettle();

    expect(find.byType(RedeLojaBadge), findsOneWidget);
    expect(find.textContaining('Rede Horizonte · Horizonte Centro'), findsOneWidget);
    expect(find.textContaining('Offline pronto · Planta v3'), findsOneWidget);

    // 3. Busca search-as-you-type tolerante a acentos + placa bipartida
    await tester.enterText(find.byKey(const Key('buyer-search-field')), 'cafe');
    await tester.pumpAndSettle();

    expect(find.text('Café Torrado Especial 500g'), findsOneWidget);
    expect(find.text('Açúcar Refinado 1kg'), findsNothing);
    expect(find.byType(PosicaoSignagePill), findsWidgets);
    expect(find.text('C01'), findsOneWidget);
    expect(find.text('ESQ · MERCEARIA'), findsOneWidget);
    expect(find.textContaining('altura dos olhos'), findsOneWidget);

    // 3b. Abrir detalhe carrega foto original sob demanda sem travar
    await tester.tap(find.byKey(const Key('buyer-product-card-prod-cafe')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('buyer-product-detail-sheet')), findsOneWidget);
    Navigator.of(
      tester.element(find.byKey(const Key('buyer-product-detail-sheet'))),
    ).pop();
    await tester.pumpAndSettle();

    // 4. Busca por codigo de barras EAN
    await tester.tap(find.byKey(const Key('buyer-scan-ean-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Açúcar Refinado 1kg'), findsOneWidget);
    expect(find.text('Café Torrado Especial 500g'), findsNothing);

    // 5. Volta para selecao com API offline -> reabre instantaneamente via cache SQLite
    await tester.pageBack();
    await tester.pumpAndSettle();

    api.offline = true;
    api.failMedia = true;
    await tester.tap(find.byKey(const Key('buyer-cached-store-11111111-1111-4111-8111-111111111111')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Offline pronto · Planta v3'), findsOneWidget);
    expect(find.text('Café Torrado Especial 500g'), findsOneWidget);

    // 6. Configuracoes -> Limpar cache offline
    await tester.tap(find.byKey(const Key('buyer-settings-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 / 5'), findsOneWidget);

    await tester.tap(find.byKey(const Key('buyer-clear-cache-btn')));
    await tester.pumpAndSettle();
    expect(await repo.listCachedStores(), isEmpty);
  });
}
