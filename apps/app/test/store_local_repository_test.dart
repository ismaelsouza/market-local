import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:planta_core/planta_core.dart';
import 'package:wayfinder_app/offline/buyer_models.dart';
import 'package:wayfinder_app/offline/buyer_sync_api_client.dart';
import 'package:wayfinder_app/offline/store_local_repository.dart';

class _FakeBuyerSyncApiClient implements BuyerSyncApiClient {
  final Map<String, StoreManifest> manifests = {};
  final Map<String, PlantaSnapshotPayload> plantas = {};
  final Map<String, CatalogoSnapshotPayload> catalogos = {};
  final Map<String, ({Uint8List bytes, String contentType})> media = {};

  Duration manifestDelay = Duration.zero;
  Object? manifestError;
  Object? mediaError;
  Object? outboxError;
  int plantaDownloads = 0;
  int catalogoDownloads = 0;
  int mediaDownloads = 0;
  final List<List<OutboxEventRecord>> sentBatches = [];
  final Set<String> ingestedKeys = {};

  @override
  Future<List<PublicStoreSummary>> listStores({
    double? lat,
    double? lon,
    String? query,
  }) async =>
      const [];

  @override
  Future<StoreManifest> getManifest({required String lojaId}) async {
    if (manifestDelay > Duration.zero) {
      await Future<void>.delayed(manifestDelay);
    }
    if (manifestError != null) {
      throw manifestError!;
    }
    final m = manifests[lojaId];
    if (m == null) {
      throw const StoreSyncException(statusCode: 404, message: 'Loja nao encontrada');
    }
    return m;
  }

  @override
  Future<PlantaSnapshotPayload> getPlantaSnapshot({
    required String lojaId,
  }) async {
    plantaDownloads++;
    return plantas[lojaId]!;
  }

  @override
  Future<CatalogoSnapshotPayload> getCatalogoSnapshot({
    required String lojaId,
  }) async {
    catalogoDownloads++;
    return catalogos[lojaId]!;
  }

  @override
  Future<({Uint8List bytes, String contentType})> downloadMedia({
    required String relativeOrAbsoluteUrl,
  }) async {
    mediaDownloads++;
    if (mediaError != null) {
      throw mediaError!;
    }
    return media[relativeOrAbsoluteUrl]!;
  }

  @override
  Future<OutboxFlushOutcome> sendOutboxEvents({
    required String lojaId,
    required List<OutboxEventRecord> events,
  }) async {
    if (outboxError != null) {
      throw outboxError!;
    }
    sentBatches.add(List.of(events));
    var accepted = 0;
    var duplicates = 0;
    final processed = <String>[];
    for (final e in events) {
      if (ingestedKeys.add(e.idempotencyKey)) {
        accepted++;
      } else {
        duplicates++;
      }
      processed.add(e.idempotencyKey);
    }
    return OutboxFlushOutcome(
      accepted: accepted,
      duplicates: duplicates,
      rejected: 0,
      processedKeys: processed,
    );
  }
}

void _seedStore(
  _FakeBuyerSyncApiClient api, {
  required String lojaId,
  required String codigo,
  required String nome,
  int versaoPlanta = 1,
  int versaoCatalogo = 1,
  String? hashPlanta,
  List<BuyerProduto>? produtos,
}) {
  final hash = hashPlanta ?? '${lojaId}_v$versaoPlanta'.padRight(64, '0');
  api.manifests[lojaId] = StoreManifest(
    lojaId: lojaId,
    redeId: 'rede-1',
    redeNome: 'Rede Horizonte',
    redeSlug: 'rede-horizonte',
    lojaCodigo: codigo,
    lojaNome: nome,
    latitude: -23.55,
    longitude: -46.63,
    versaoPlanta: versaoPlanta,
    versaoCatalogo: versaoCatalogo,
    hashPlanta: hash,
    updatedAt: '2026-11-30T02:00:00.000Z',
  );
  api.plantas[lojaId] = PlantaSnapshotPayload(
    lojaId: lojaId,
    redeId: 'rede-1',
    versaoPlanta: versaoPlanta,
    hashPlanta: hash,
    georreferenciamento: const GeorreferenciamentoAfim(
      latitude: -23.55,
      longitude: -46.63,
      azimute: 90,
    ),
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
  api.catalogos[lojaId] = CatalogoSnapshotPayload(
    lojaId: lojaId,
    redeId: 'rede-1',
    versaoCatalogo: versaoCatalogo,
    versaoPlanta: versaoPlanta,
    produtos: produtos ??
        [
          BuyerProduto(
            id: '$lojaId-prod-1',
            codigoInterno: 'COD-01',
            nome: 'Café Torrado Especial 500g',
            marca: 'Pilão',
            categoria: 'Mercearia',
            sinonimos: const ['cafe em po', 'expresso'],
            eans: const ['7891000100103'],
            fotoUrl: '/stores/$lojaId/produtos/$lojaId-prod-1/foto/original',
            miniaturaUrl:
                '/stores/$lojaId/produtos/$lojaId-prod-1/foto/miniatura',
            alocacoes: const [
              BuyerAlocacao(
                id: 'aloc-sec',
                posicaoId: 'gond-1:direita:2',
                posicaoCodigo: 'C01-D02',
                corredor: 'C01',
                lado: 'direita',
                secaoId: 'sec-1',
                secaoNome: 'Mercearia',
                tipo: AlocacaoTipo.secundaria,
                dica: 'ponta',
              ),
              BuyerAlocacao(
                id: 'aloc-prin',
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
          BuyerProduto(
            id: '$lojaId-prod-2',
            codigoInterno: 'COD-02',
            nome: 'Açúcar Refinado União 1kg',
            marca: 'União',
            categoria: 'Laticínios e Matinais',
            sinonimos: const ['acucar branco'],
            eans: const ['7891910000197'],
            alocacoes: const [],
          ),
        ],
  );
}

void main() {
  test('StoreLocalRepository sincroniza atomicamente, abre cache local em timeout de manifesto e faz busca offline tolerante a acentos', () async {
    var fakeTime = DateTime.utc(2026, 11, 30, 1, 0, 0);
    final repo = StoreLocalRepository.inMemory(
      manifestTimeout: const Duration(milliseconds: 50),
      clock: () {
        fakeTime = fakeTime.add(const Duration(seconds: 1));
        return fakeTime;
      },
    );
    addTearDown(repo.close);

    final api = _FakeBuyerSyncApiClient();
    _seedStore(api, lojaId: 'loja-1', codigo: 'LJ-01', nome: 'Centro');

    // 1. Sync inicial baixa Planta + Catalogo
    final first = await repo.syncStore(lojaId: 'loja-1', apiClient: api);
    expect(first.fromOfflineCache, isFalse);
    expect(first.updatedPlanta, isTrue);
    expect(first.updatedCatalogo, isTrue);
    expect(api.plantaDownloads, 1);
    expect(api.catalogoDownloads, 1);

    // 2. Sync repetido com mesma versao nao baixa snapshots novamente
    final second = await repo.syncStore(lojaId: 'loja-1', apiClient: api);
    expect(second.fromOfflineCache, isFalse);
    expect(second.updatedPlanta, isFalse);
    expect(second.updatedCatalogo, isFalse);
    expect(api.plantaDownloads, 1);
    expect(api.catalogoDownloads, 1);

    // 3. Timeout no manifesto abre cache SQLite imediatamente
    api.manifestDelay = const Duration(milliseconds: 200);
    final offlineFallback = await repo.syncStore(lojaId: 'loja-1', apiClient: api);
    expect(offlineFallback.fromOfflineCache, isTrue);
    expect(offlineFallback.store.manifest.lojaNome, 'Centro');

    // 4. Atualizacao parcial + rollback automatico da transacao se falhar no meio
    api.manifestDelay = Duration.zero;
    _seedStore(
      api,
      lojaId: 'loja-1',
      codigo: 'LJ-01',
      nome: 'Centro Atualizada',
      versaoPlanta: 1,
      versaoCatalogo: 2,
      produtos: const [
        BuyerProduto(
          id: 'loja-1-prod-3',
          codigoInterno: 'COD-03',
          nome: 'Farinha Especial',
          alocacoes: [],
        ),
      ],
    );
    await expectLater(
      repo.syncStore(
        lojaId: 'loja-1',
        apiClient: api,
        testFailMidTransaction: () => true,
      ),
      throwsA(anything),
    );
    final stillIntact = await repo.getCachedStore('loja-1');
    expect(stillIntact?.manifest.versaoCatalogo, 1);
    final beforeCommitSearch = await repo.searchProdutos(
      lojaId: 'loja-1',
      query: 'cafe',
    );
    expect(beforeCommitSearch, hasLength(1));

    // Agora confirma v2 sem erro: atualiza apenas catalogo sem baixar planta de novo
    final plantaCountBefore = api.plantaDownloads;
    final updated = await repo.syncStore(lojaId: 'loja-1', apiClient: api);
    expect(updated.updatedPlanta, isFalse);
    expect(updated.updatedCatalogo, isTrue);
    expect(api.plantaDownloads, plantaCountBefore);

    // Restaura catalogo rico para validar busca offline por acentos, sinonimo, categoria e EAN
    _seedStore(
      api,
      lojaId: 'loja-1',
      codigo: 'LJ-01',
      nome: 'Centro',
      versaoPlanta: 1,
      versaoCatalogo: 3,
    );
    await repo.syncStore(lojaId: 'loja-1', apiClient: api);

    final byAccent = await repo.searchProdutos(lojaId: 'loja-1', query: 'acucar');
    expect(byAccent.map((p) => p.codigoInterno), ['COD-02']);

    final byMultiToken = await repo.searchProdutos(
      lojaId: 'loja-1',
      query: 'cafe 500g',
    );
    expect(byMultiToken.map((p) => p.codigoInterno), ['COD-01']);

    final bySyn = await repo.searchProdutos(lojaId: 'loja-1', query: 'expresso');
    expect(bySyn.map((p) => p.codigoInterno), ['COD-01']);
    expect(bySyn.single.alocacoes.first.tipo, AlocacaoTipo.principal);
    expect(bySyn.single.alocacoes.first.posicaoCodigo, 'C01-E01');

    final byCat = await repo.searchProdutos(
      lojaId: 'loja-1',
      categoria: 'Laticínios e Matinais',
    );
    expect(byCat.map((p) => p.codigoInterno), ['COD-02']);

    final byEan = await repo.searchProdutos(
      lojaId: 'loja-1',
      ean: '7891000100103',
    );
    expect(byEan.map((p) => p.codigoInterno), ['COD-01']);

    // 5. Cache de midia sob demanda
    api.media['/stores/loja-1/produtos/loja-1-prod-1/foto/miniatura'] = (
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      contentType: 'image/webp',
    );
    final firstThumb = await repo.loadMediaOnDemand(
      lojaId: 'loja-1',
      produtoId: 'loja-1-prod-1',
      variant: 'miniatura',
      mediaUrl: '/stores/loja-1/produtos/loja-1-prod-1/foto/miniatura',
      apiClient: api,
    );
    expect(firstThumb?.fromCache, isFalse);
    expect(api.mediaDownloads, 1);

    api.mediaError = Exception('sem internet');
    final cachedThumb = await repo.loadMediaOnDemand(
      lojaId: 'loja-1',
      produtoId: 'loja-1-prod-1',
      variant: 'miniatura',
      mediaUrl: '/stores/loja-1/produtos/loja-1-prod-1/foto/miniatura',
      apiClient: api,
    );
    expect(cachedThumb?.fromCache, isTrue);
    expect(cachedThumb?.bytes, Uint8List.fromList([1, 2, 3, 4]));

    final missingMediaOffline = await repo.loadMediaOnDemand(
      lojaId: 'loja-1',
      produtoId: 'loja-1-prod-1',
      variant: 'original',
      mediaUrl: '/stores/loja-1/produtos/loja-1-prod-1/foto/original',
      apiClient: api,
    );
    expect(missingMediaOffline, isNull);
  });

  test('StoreLocalRepository mantem politica LRU de 5 Lojas e limpa cache manualmente', () async {
    var fakeTime = DateTime.utc(2026, 11, 30, 1, 0, 0);
    final repo = StoreLocalRepository.inMemory(
      clock: () {
        fakeTime = fakeTime.add(const Duration(seconds: 5));
        return fakeTime;
      },
    );
    addTearDown(repo.close);

    final api = _FakeBuyerSyncApiClient();
    for (int i = 1; i <= 6; i++) {
      _seedStore(api, lojaId: 'loja-$i', codigo: 'LJ-0$i', nome: 'Loja $i');
    }

    for (int i = 1; i <= 5; i++) {
      await repo.syncStore(lojaId: 'loja-$i', apiClient: api);
    }
    expect((await repo.listCachedStores()).length, 5);

    // Reacessa loja-1 para torna-la mais recente que loja-2
    await repo.syncStore(lojaId: 'loja-1', apiClient: api);
    // Sincroniza loja-6 -> deve remover loja-2 (menos recente)
    await repo.syncStore(lojaId: 'loja-6', apiClient: api);

    final remainingIds =
        (await repo.listCachedStores()).map((s) => s.manifest.lojaId).toSet();
    expect(remainingIds, {'loja-1', 'loja-3', 'loja-4', 'loja-5', 'loja-6'});
    expect(await repo.getCachedStore('loja-2'), isNull);
    expect(await repo.searchProdutos(lojaId: 'loja-2', query: 'cafe'), isEmpty);

    await repo.clearAllCache();
    expect(await repo.listCachedStores(), isEmpty);
  });

  test('StoreLocalRepository enfileira outbox sem duplicar, envia em lote na reconexao e encontra secao e similares', () async {
    final repo = StoreLocalRepository.inMemory();
    addTearDown(repo.close);

    final api = _FakeBuyerSyncApiClient();
    final hash = 'sec_hash_1'.padRight(64, '0');
    api.manifests['loja-sec'] = StoreManifest(
      lojaId: 'loja-sec',
      redeId: 'rede-1',
      redeNome: 'Rede Horizonte',
      redeSlug: 'rede-horizonte',
      lojaCodigo: 'LJ-S1',
      lojaNome: 'Loja Secao',
      versaoPlanta: 1,
      versaoCatalogo: 1,
      hashPlanta: hash,
      updatedAt: '2026-11-30T03:00:00.000Z',
    );
    api.plantas['loja-sec'] = PlantaSnapshotPayload(
      lojaId: 'loja-sec',
      redeId: 'rede-1',
      versaoPlanta: 1,
      hashPlanta: hash,
      documento: const PlantaDocument(
        schemaVersion: 1,
        blocks: [
          WalkableBoundaryBlock(id: 'wb-1', x: 0, y: 0, width: 14, height: 12),
          SectionBlock(
            id: 'sec-lat',
            x: 8,
            y: 2,
            width: 4,
            height: 6,
            nome: 'Laticínios',
          ),
        ],
      ),
      posicoes: [],
    );
    api.catalogos['loja-sec'] = const CatalogoSnapshotPayload(
      lojaId: 'loja-sec',
      redeId: 'rede-1',
      versaoCatalogo: 1,
      versaoPlanta: 1,
      produtos: [
        BuyerProduto(
          id: 'p-iog-sem-pos',
          codigoInterno: 'IOG-1',
          nome: 'Iogurte Grego Natural',
          categoria: 'Laticinios',
          alocacoes: [],
        ),
        BuyerProduto(
          id: 'p-leite-mapeado',
          codigoInterno: 'LEI-1',
          nome: 'Leite Integral 1L',
          categoria: 'Laticínios',
          alocacoes: [
            BuyerAlocacao(
              id: 'al-1',
              posicaoId: 'g1:esq:1',
              posicaoCodigo: 'C04-E01',
              corredor: 'C04',
              lado: 'esquerda',
              tipo: AlocacaoTipo.principal,
            ),
          ],
        ),
        BuyerProduto(
          id: 'p-queijo-mapeado',
          codigoInterno: 'QUE-1',
          nome: 'Queijo Minas Frescal',
          categoria: 'Laticínios',
          alocacoes: [
            BuyerAlocacao(
              id: 'al-2',
              posicaoId: 'g1:esq:2',
              posicaoCodigo: 'C04-E02',
              corredor: 'C04',
              lado: 'esquerda',
              tipo: AlocacaoTipo.principal,
            ),
          ],
        ),
      ],
    );

    await repo.syncStore(lojaId: 'loja-sec', apiClient: api);

    // 1. Correspondencia de secao tematica tolerante a acentos e similares mapeados
    final sectionMatch = await repo.findMatchingSection(
      lojaId: 'loja-sec',
      categoria: 'Laticinios',
    );
    expect(sectionMatch?.sectionId, 'sec-lat');
    expect(sectionMatch?.sectionNome, 'Laticínios');
    expect(sectionMatch?.center.x, closeTo(10.0, 1e-6));
    expect(sectionMatch?.center.y, closeTo(5.0, 1e-6));

    final noSection = await repo.findMatchingSection(
      lojaId: 'loja-sec',
      categoria: 'Especiarias',
    );
    expect(noSection, isNull);

    final similares = await repo.findSimilarMappedProdutos(
      lojaId: 'loja-sec',
      produto: const BuyerProduto(
        id: 'p-iog-sem-pos',
        codigoInterno: 'IOG-1',
        nome: 'Iogurte Grego Natural',
        categoria: 'Laticinios',
      ),
    );
    expect(similares.map((p) => p.id), ['p-leite-mapeado', 'p-queijo-mapeado']);

    // 2. Enfileiramento idempotente offline no SQLite
    await repo.enqueueOutboxEvent(
      OutboxEventRecord(
        idempotencyKey: 'avisar:loja-sec:p-iog-sem-pos',
        lojaId: 'loja-sec',
        tipo: OutboxEventType.avisarLojaMapear,
        produtoId: 'p-iog-sem-pos',
        occurredAt: DateTime.utc(2026, 11, 30, 3, 1, 0),
      ),
    );
    await repo.enqueueOutboxEvent(
      OutboxEventRecord(
        idempotencyKey: 'avisar:loja-sec:p-iog-sem-pos',
        lojaId: 'loja-sec',
        tipo: OutboxEventType.avisarLojaMapear,
        produtoId: 'p-iog-sem-pos',
        occurredAt: DateTime.utc(2026, 11, 30, 3, 2, 0),
      ),
    );
    await repo.enqueueOutboxEvent(
      OutboxEventRecord(
        idempotencyKey: 'busca:loja-sec:p-iog-sem-pos',
        lojaId: 'loja-sec',
        tipo: OutboxEventType.buscaSemAlocacao,
        produtoId: 'p-iog-sem-pos',
        termoBusca: 'iogurte',
        occurredAt: DateTime.utc(2026, 11, 30, 3, 2, 10),
      ),
    );

    final pending = await repo.listPendingOutboxEvents(lojaId: 'loja-sec');
    expect(pending, hasLength(2));

    // Limpar cache de lojas NAO apaga fila outbox pendente
    await repo.clearAllCache();
    expect(
      await repo.listPendingOutboxEvents(lojaId: 'loja-sec'),
      hasLength(2),
    );

    // Falha de rede mantem fila intacta
    api.outboxError = Exception('offline');
    await expectLater(
      repo.flushOutbox(apiClient: api, lojaId: 'loja-sec'),
      throwsException,
    );
    expect(
      await repo.listPendingOutboxEvents(lojaId: 'loja-sec'),
      hasLength(2),
    );

    // Na reconexao, envia em lote e drena a fila local
    api.outboxError = null;
    final flushed = await repo.flushOutbox(apiClient: api, lojaId: 'loja-sec');
    expect(flushed.accepted, 2);
    expect(await repo.listPendingOutboxEvents(lojaId: 'loja-sec'), isEmpty);

    // Reenvio da mesma chave mesmo apos drenagem ou com resposta de duplicata no servidor tambem drena
    await repo.enqueueOutboxEvent(
      OutboxEventRecord(
        idempotencyKey: 'avisar:loja-sec:p-iog-sem-pos',
        lojaId: 'loja-sec',
        tipo: OutboxEventType.avisarLojaMapear,
        produtoId: 'p-iog-sem-pos',
        occurredAt: DateTime.utc(2026, 11, 30, 3, 3, 0),
      ),
    );
    final dupFlushed = await repo.flushOutbox(apiClient: api, lojaId: 'loja-sec');
    expect(dupFlushed.accepted, 0);
    expect(dupFlushed.duplicates, 1);
    expect(await repo.listPendingOutboxEvents(lojaId: 'loja-sec'), isEmpty);
  });
}
