import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/buyer/buyer_search_screen.dart';
import 'package:wayfinder_app/navigation/navigation_2d_screen.dart';
import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';
import 'package:wayfinder_app/offline/store_local_repository.dart';

class _ArFlowApiStub implements BuyerSyncApiClient {
  final List<OutboxEventRecord> sentEvents = [];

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
        hashPlanta: 'h_ar'.padRight(64, '0'),
        updatedAt: '2026-11-30T14:00:00.000Z',
      );

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async =>
      const PlantaSnapshotPayload(
        lojaId: 'loja-ar',
        redeId: 'rede-1',
        versaoPlanta: 1,
        hashPlanta: 'h_ar000000000000000000000000000000000000000000000000000000000000',
        georreferenciamento: GeorreferenciamentoAfim(
          latitude: -23.5505,
          longitude: -46.6333,
          azimute: 0.0,
        ),
        documento: PlantaDocument(
          schemaVersion: 1,
          georreferenciamento: GeorreferenciamentoAfim(
            latitude: -23.5505,
            longitude: -46.6333,
            azimute: 0.0,
          ),
          blocks: [
            WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 24, height: 12),
            OpeningBlock(
              id: 'open-ent',
              x: 1,
              y: 0,
              width: 2,
              rotation: 0,
              kind: OpeningKind.entradaPrincipal,
            ),
            GondolaRunBlock(
              id: 'gond-1',
              corredor: 'C02',
              x: 4,
              y: 4,
              length: 14,
              depth: 1,
              rotation: 0,
              modulos: 4,
              lados: GondolaLados.ambos,
            ),
            AnchorBlock(
              id: 'anc-1',
              codigo: 'ANC-01',
              x: 2,
              y: 2,
              rotation: 0,
              ativa: true,
              tagId: 1,
            ),
            AnchorBlock(
              id: 'anc-2',
              codigo: 'ANC-02',
              x: 9,
              y: 2,
              rotation: 0,
              ativa: true,
              tagId: 2,
            ),
          ],
        ),
        posicoes: [
          PublicPosicao(
            id: 'pos-azeite',
            gondolaId: 'gond-1',
            codigo: 'C02-E02',
            corredor: 'C02',
            lado: 'esquerda',
            secaoNome: 'Azeites',
            x: 12,
            y: 4,
            paradaX: 12,
            paradaY: 2.5,
          ),
          PublicPosicao(
            id: 'pos-macarrao',
            gondolaId: 'gond-1',
            codigo: 'C02-E03',
            corredor: 'C02',
            lado: 'esquerda',
            secaoNome: 'Massas',
            x: 15,
            y: 4,
            paradaX: 15,
            paradaY: 2.5,
          ),
        ],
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
            id: 'prod-azeite',
            codigoInterno: 'COD-AZE',
            nome: 'Azeite Extra Virgem 500ml',
            categoria: 'Mercearia',
            alocacoes: [
              BuyerAlocacao(
                id: 'aloc-azeite',
                posicaoId: 'pos-azeite',
                posicaoCodigo: 'C02-E02',
                corredor: 'C02',
                lado: 'esquerda',
                secaoNome: 'Azeites',
                tipo: AlocacaoTipo.principal,
                dica: 'Prateleira media, altura dos olhos',
              ),
            ],
          ),
          BuyerProduto(
            id: 'prod-macarrao',
            codigoInterno: 'COD-MAC',
            nome: 'Macarrao Espaguete 500g',
            categoria: 'Mercearia',
            alocacoes: [
              BuyerAlocacao(
                id: 'aloc-macarrao',
                posicaoId: 'pos-macarrao',
                posicaoCodigo: 'C02-E03',
                corredor: 'C02',
                lado: 'esquerda',
                secaoNome: 'Massas',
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
    throw Exception('sem midia');
  }

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async {
    sentEvents.addAll(events);
    return OutboxFlushOutcome(
      accepted: events.length,
      duplicates: 0,
      rejected: 0,
      processedKeys: [for (final e in events) e.idempotencyKey],
    );
  }
}

void main() {
  testWidgets(
    'Fluxo completo AR simulado: HUD fosco sem blur, minimapa com ancora proxima, toggle AR<->2D, perda VIO, chegada e preservacao de calibracao',
    (tester) async {
      final repo = StoreLocalRepository.inMemory();
      addTearDown(repo.close);
      final api = _ArFlowApiStub();
      final outcome = await repo.syncStore(lojaId: 'loja-ar', apiClient: api);
      final tracker = SimulatedSpatialTracker(isArSupported: true);
      addTearDown(tracker.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: BuyerSearchScreen(
            storeOutcome: outcome,
            repository: repo,
            apiClient: api,
            spatialTracker: tracker,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Abre navegacao para Azeite
      await tester.tap(find.byKey(const Key('buyer-navigate-prod-azeite')));
      await tester.pumpAndSettle();
      expect(find.byType(Navigation2dScreen), findsOneWidget);

      // Cenario 1: leitura com 1 frame rejeitada; 2 frames calibra e entra no HUD AR sem blur
      tracker.emitAnchorRead(
        anchorId: 'anc-1',
        anchorPose: const MetricPoint(2, 2),
        consistentFrames: 1,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-ar-camera-view')), findsNothing);

      tracker.emitAnchorRead(
        anchorId: 'anc-1',
        anchorPose: const MetricPoint(2, 2),
        consistentFrames: 2,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('nav-ar-camera-view')), findsOneWidget);
      expect(find.byKey(const Key('nav-ar-arrow')), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(ShaderMask), findsNothing);
      expect(find.byKey(const Key('ar-minimap-container')), findsOneWidget);
      expect(find.byKey(const Key('ar-nearest-anchor-label')), findsOneWidget);
      expect(find.textContaining('ANC-01'), findsWidgets);

      // Recolhe e expande minimapa
      await tester.tap(find.byKey(const Key('ar-minimap-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ar-minimap-canvas')), findsNothing);
      await tester.tap(find.byKey(const Key('ar-minimap-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ar-minimap-canvas')), findsOneWidget);

      // Cenario 2: recalibracao <= 2.0m apos andar perto de ANC-02
      tracker.emitPose(pose: const MetricPoint(8.0, 2.0), dtSeconds: 1.0);
      await tester.pumpAndSettle();
      expect(find.textContaining('ANC-02'), findsWidgets);

      tracker.emitAnchorRead(
        anchorId: 'anc-2',
        anchorPose: const MetricPoint(9.0, 2.0),
        consistentFrames: 2,
      );
      await tester.pumpAndSettle();

      // Cenario 3: toggle manual AR <-> 2D e perda VIO >= 3s forca 2D automatico
      await tester.tap(find.byKey(const Key('nav-toggle-mode-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-2d-canvas')), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-toggle-mode-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-ar-camera-view')), findsOneWidget);

      tracker.simulateVioLoss(seconds: 3.5);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-2d-canvas')), findsOneWidget);
      expect(
        api.sentEvents.map((e) => e.tipo),
        contains(OutboxEventType.recalibracaoOuPerdaTracking),
      );

      // Recalibra em ANC-02 e caminha ate <= 2.0m do destino (12, 2.5)
      tracker.emitAnchorRead(
        anchorId: 'anc-2',
        anchorPose: const MetricPoint(11.0, 2.5),
        consistentFrames: 2,
      );
      await tester.pumpAndSettle();

      // Cenario 4: Card de chegada com dica, "Encontrei" (outbox) e "Buscar outro produto" preservando calibracao
      expect(find.byKey(const Key('nav-arrival-card')), findsOneWidget);
      expect(find.textContaining('Prateleira media'), findsWidgets);

      await tester.tap(find.byKey(const Key('nav-arrival-found-btn')));
      await tester.pumpAndSettle();
      expect(
        api.sentEvents.map((e) => e.tipo),
        contains(OutboxEventType.chegadaConfirmada),
      );

      await tester.tap(find.byKey(const Key('nav-arrival-search-another-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(BuyerSearchScreen), findsOneWidget);

      // Abre segundo produto ja calibrado sem precisar ler nova ancora
      await tester.tap(find.byKey(const Key('buyer-navigate-prod-macarrao')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-ar-camera-view')), findsOneWidget);
    },
  );
}
