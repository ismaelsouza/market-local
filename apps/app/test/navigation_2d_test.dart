import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/buyer/buyer_search_screen.dart';
import 'package:wayfinder_app/buyer/location_provider.dart';
import 'package:wayfinder_app/navigation/navigation_2d_screen.dart';
import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';
import 'package:wayfinder_app/offline/store_local_repository.dart';

class _NavSyncApiStub implements BuyerSyncApiClient {
  _NavSyncApiStub({this.withGeoref = true});

  final bool withGeoref;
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
        hashPlanta: 'h_nav'.padRight(64, '0'),
        updatedAt: '2026-11-30T10:00:00.000Z',
      );

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async =>
      PlantaSnapshotPayload(
        lojaId: lojaId,
        redeId: 'rede-1',
        versaoPlanta: 1,
        hashPlanta: 'h_nav'.padRight(64, '0'),
        georreferenciamento: withGeoref
            ? const GeorreferenciamentoAfim(
                latitude: -23.5505,
                longitude: -46.6333,
                azimute: 0.0,
              )
            : null,
        documento: PlantaDocument(
          schemaVersion: 1,
          georreferenciamento: withGeoref
              ? const GeorreferenciamentoAfim(
                  latitude: -23.5505,
                  longitude: -46.6333,
                  azimute: 0.0,
                )
              : null,
          blocks: const [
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
              corredor: 'C01',
              x: 4,
              y: 4,
              length: 16,
              depth: 1,
              rotation: 0,
              modulos: 4,
              lados: GondolaLados.ambos,
            ),
            AnchorBlock(
              id: 'anc-1',
              codigo: 'ANC-01',
              x: 18,
              y: 2,
              rotation: 0,
              ativa: true,
              tagId: 1,
            ),
          ],
        ),
        posicoes: const [
          PublicPosicao(
            id: 'pos-far',
            gondolaId: 'gond-1',
            codigo: 'C01-E01',
            corredor: 'C01',
            lado: 'esquerda',
            x: 5,
            y: 4,
            paradaX: 5,
            paradaY: 2.5,
          ),
          PublicPosicao(
            id: 'pos-near',
            gondolaId: 'gond-1',
            codigo: 'C01-E04',
            corredor: 'C01',
            lado: 'esquerda',
            x: 17,
            y: 4,
            paradaX: 17,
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
            id: 'prod-cafe',
            codigoInterno: 'COD-CAFE',
            nome: 'Cafe Especial 500g',
            categoria: 'Mercearia',
            alocacoes: [
              BuyerAlocacao(
                id: 'aloc-principal',
                posicaoId: 'pos-far',
                posicaoCodigo: 'C01-E01',
                corredor: 'C01',
                lado: 'esquerda',
                secaoNome: 'Mercearia',
                tipo: AlocacaoTipo.principal,
              ),
              BuyerAlocacao(
                id: 'aloc-secundaria',
                posicaoId: 'pos-near',
                posicaoCodigo: 'C01-E04',
                corredor: 'C01',
                lado: 'esquerda',
                secaoNome: 'Oferta',
                tipo: AlocacaoTipo.secundaria,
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
    'Navegacao 2D escolhe principal antes da calibracao, seleciona alocacao mais proxima apos ancora, alterna em 1 toque e registra outbox',
    (tester) async {
      final repo = StoreLocalRepository.inMemory();
      addTearDown(repo.close);
      final api = _NavSyncApiStub(withGeoref: true);
      final outcome = await repo.syncStore(lojaId: 'loja-nav', apiClient: api);
      final tracker = SimulatedSpatialTracker(isArSupported: false);
      addTearDown(tracker.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: BuyerSearchScreen(
            storeOutcome: outcome,
            repository: repo,
            apiClient: api,
            spatialTracker: tracker,
            locationProvider: () async => const GeoCoordinates(
              latitude: -23.5505,
              longitude: -46.6333,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Abre navegacao 2D diretamente pela busca do Comprador
      await tester.tap(find.byKey(const Key('buyer-navigate-prod-cafe')));
      await tester.pumpAndSettle();

      expect(find.byType(Navigation2dScreen), findsOneWidget);
      expect(find.byKey(const Key('nav-2d-canvas')), findsOneWidget);

      // Com georreferenciamento e antes da calibracao, mostra badge de GPS pre-calibracao e usa principal (C01-E01)
      expect(find.byKey(const Key('nav-gps-precalib-badge')), findsOneWidget);
      expect(find.textContaining('C01-E01'), findsWidgets);

      // Leitura com 1 frame e ignorada; 3 frames calibra na ancora ANC-01 (x=18, y=2) perto de pos-near (C01-E04)
      tracker.emitAnchorRead(
        anchorId: 'anc-1',
        anchorPose: const MetricPoint(18, 2),
        consistentFrames: 1,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-gps-precalib-badge')), findsOneWidget);

      tracker.emitAnchorRead(
        anchorId: 'anc-1',
        anchorPose: const MetricPoint(18, 2),
        consistentFrames: 3,
      );
      await tester.pumpAndSettle();

      // Apos calibrar em (18, 2), GPS pre-calibrado some e escolhe automaticamente a alocacao mais proxima (C01-E04)
      expect(find.byKey(const Key('nav-gps-precalib-badge')), findsNothing);
      expect(find.textContaining('C01-E04'), findsWidgets);

      // Troca em 1 toque volta para alocacao principal (C01-E01)
      await tester.tap(find.byKey(const Key('nav-switch-alocacao-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('C01-E01'), findsWidgets);

      // Perda de VIO >= 3s degrada confianca para perdida e registra evento outbox
      tracker.simulateVioLoss(seconds: 3.5);
      await tester.pumpAndSettle();

      expect(find.textContaining('Perdida'), findsWidgets);
      expect(
        api.sentEvents.map((e) => e.tipo),
        containsAll([
          OutboxEventType.navegacaoIniciada,
          OutboxEventType.recalibracaoOuPerdaTracking,
        ]),
      );
    },
  );
}
