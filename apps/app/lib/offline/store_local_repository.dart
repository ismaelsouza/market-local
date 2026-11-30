import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:planta_core/planta_core.dart';

import '../alocacoes/alocacoes_models.dart';
import 'buyer_models.dart';
import 'buyer_sync_api_client.dart';
import 'store_local_executor.dart';
import 'text_normalizer.dart';
import 'wayfinder_local_db.dart';

const int maxLruCachedStores = 5;

abstract interface class _LocalStorageDriver {
  Future<CachedStoreData?> getCachedStore(String lojaId);
  Future<List<CachedStoreData>> listCachedStores();
  Future<void> touchStore(String lojaId, int nowMs);
  Future<void> saveSyncedStore({
    required StoreManifest manifest,
    required PlantaSnapshotPayload planta,
    required List<BuyerProduto>? produtosToReplace,
    required int nowMs,
    bool Function()? testFailMidTransaction,
  });
  Future<List<BuyerProduto>> searchProdutos({
    required String lojaId,
    String query = '',
    String? categoria,
    String? ean,
  });
  Future<List<String>> listCategories(String lojaId);
  Future<CachedMediaPayload?> getCachedMedia({
    required String lojaId,
    required String produtoId,
    required String variant,
  });
  Future<void> saveMedia({
    required String lojaId,
    required String produtoId,
    required String variant,
    required String contentType,
    required Uint8List bytes,
    required int nowMs,
  });
  Future<void> clearAllCache();
  Future<void> close();
}

String _buildSearchText(BuyerProduto produto) {
  final parts = <String>[
    produto.nome,
    produto.codigoInterno,
    if (produto.marca != null) produto.marca!,
    if (produto.categoria != null) produto.categoria!,
    ...produto.sinonimos,
    ...produto.eans,
  ];
  return normalizeSearchText(parts.join(' '));
}

class _DriftStorageDriver implements _LocalStorageDriver {
  _DriftStorageDriver(this._db);

  final WayfinderLocalDb _db;

  CachedStoreData _mapStoreRow(QueryRow row, int produtosCount) {
    final manifest = StoreManifest(
      lojaId: row.read<String>('loja_id'),
      redeId: row.read<String>('rede_id'),
      redeNome: row.read<String>('rede_nome'),
      redeSlug: row.read<String>('rede_slug'),
      lojaCodigo: row.read<String>('loja_codigo'),
      lojaNome: row.read<String>('loja_nome'),
      latitude: row.readNullable<double>('latitude'),
      longitude: row.readNullable<double>('longitude'),
      versaoPlanta: row.read<int>('versao_planta'),
      versaoCatalogo: row.read<int>('versao_catalogo'),
      hashPlanta: row.read<String>('hash_planta'),
      updatedAt: row.read<String>('updated_at'),
    );

    final georrefJson = row.readNullable<String>('georref_json');
    final georref = georrefJson != null
        ? GeorreferenciamentoAfim.fromJson(
            jsonDecode(georrefJson) as Map<String, dynamic>,
          )
        : null;
    final documento = PlantaDocument.fromJson(
      jsonDecode(row.read<String>('planta_json')) as Map<String, dynamic>,
    );
    final posicoesList =
        jsonDecode(row.read<String>('posicoes_json')) as List<dynamic>;

    return CachedStoreData(
      manifest: manifest,
      planta: PlantaSnapshotPayload(
        lojaId: manifest.lojaId,
        redeId: manifest.redeId,
        versaoPlanta: manifest.versaoPlanta,
        hashPlanta: manifest.hashPlanta,
        georreferenciamento: georref,
        documento: documento,
        posicoes: [
          for (final item in posicoesList)
            PublicPosicao.fromJson(item as Map<String, dynamic>),
        ],
      ),
      produtosCount: produtosCount,
      lastAccessedAt: DateTime.fromMillisecondsSinceEpoch(
        row.read<int>('last_accessed_at'),
        isUtc: true,
      ),
    );
  }

  @override
  Future<CachedStoreData?> getCachedStore(String lojaId) async {
    final rows = await _db.customSelect(
      '''
      SELECT s.*,
             (SELECT COUNT(*) FROM cached_produtos cp WHERE cp.loja_id = s.loja_id) AS produtos_count
        FROM cached_stores s
       WHERE s.loja_id = ?1
       LIMIT 1
      ''',
      variables: [Variable<String>(lojaId)],
    ).get();
    if (rows.isEmpty) return null;
    final row = rows.first;
    return _mapStoreRow(row, row.read<int>('produtos_count'));
  }

  @override
  Future<List<CachedStoreData>> listCachedStores() async {
    final rows = await _db.customSelect(
      '''
      SELECT s.*,
             (SELECT COUNT(*) FROM cached_produtos cp WHERE cp.loja_id = s.loja_id) AS produtos_count
        FROM cached_stores s
       ORDER BY s.last_accessed_at DESC, s.rowid DESC
      ''',
    ).get();
    return [
      for (final row in rows)
        _mapStoreRow(row, row.read<int>('produtos_count')),
    ];
  }

  @override
  Future<void> touchStore(String lojaId, int nowMs) async {
    await _db.customUpdate(
      'UPDATE cached_stores SET last_accessed_at = ?1 WHERE loja_id = ?2',
      variables: [Variable<int>(nowMs), Variable<String>(lojaId)],
    );
  }

  @override
  Future<void> saveSyncedStore({
    required StoreManifest manifest,
    required PlantaSnapshotPayload planta,
    required List<BuyerProduto>? produtosToReplace,
    required int nowMs,
    bool Function()? testFailMidTransaction,
  }) async {
    await _db.transaction(() async {
      final georrefStr = planta.georreferenciamento != null
          ? jsonEncode(planta.georreferenciamento!.toJson())
          : null;
      final plantaStr = jsonEncode(planta.documento.toJson());
      final posicoesStr = jsonEncode([
        for (final p in planta.posicoes) p.toJson(),
      ]);

      await _db.customInsert(
        '''
        INSERT INTO cached_stores (
          loja_id, rede_id, rede_nome, rede_slug, loja_codigo, loja_nome,
          latitude, longitude, versao_planta, versao_catalogo, hash_planta,
          updated_at, georref_json, planta_json, posicoes_json, last_accessed_at
        ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16)
        ON CONFLICT (loja_id) DO UPDATE SET
          rede_id = excluded.rede_id,
          rede_nome = excluded.rede_nome,
          rede_slug = excluded.rede_slug,
          loja_codigo = excluded.loja_codigo,
          loja_nome = excluded.loja_nome,
          latitude = excluded.latitude,
          longitude = excluded.longitude,
          versao_planta = excluded.versao_planta,
          versao_catalogo = excluded.versao_catalogo,
          hash_planta = excluded.hash_planta,
          updated_at = excluded.updated_at,
          georref_json = excluded.georref_json,
          planta_json = excluded.planta_json,
          posicoes_json = excluded.posicoes_json,
          last_accessed_at = excluded.last_accessed_at
        ''',
        variables: [
          Variable<String>(manifest.lojaId),
          Variable<String>(manifest.redeId),
          Variable<String>(manifest.redeNome),
          Variable<String>(manifest.redeSlug),
          Variable<String>(manifest.lojaCodigo),
          Variable<String>(manifest.lojaNome),
          Variable<double>(manifest.latitude),
          Variable<double>(manifest.longitude),
          Variable<int>(manifest.versaoPlanta),
          Variable<int>(manifest.versaoCatalogo),
          Variable<String>(manifest.hashPlanta),
          Variable<String>(manifest.updatedAt),
          Variable<String>(georrefStr),
          Variable<String>(plantaStr),
          Variable<String>(posicoesStr),
          Variable<int>(nowMs),
        ],
      );

      if (produtosToReplace != null) {
        await _db.customUpdate(
          'DELETE FROM cached_produtos WHERE loja_id = ?1',
          variables: [Variable<String>(manifest.lojaId)],
        );

        if (testFailMidTransaction != null && testFailMidTransaction()) {
          throw StateError('Falha simulada durante gravacao atomica.');
        }

        for (final prod in produtosToReplace) {
          await _db.customInsert(
            '''
            INSERT INTO cached_produtos (
              loja_id, produto_id, codigo_interno, nome, marca, categoria,
              sinonimos_json, eans_json, foto_url, miniatura_url, search_text
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
            ''',
            variables: [
              Variable<String>(manifest.lojaId),
              Variable<String>(prod.id),
              Variable<String>(prod.codigoInterno),
              Variable<String>(prod.nome),
              Variable<String>(prod.marca),
              Variable<String>(prod.categoria),
              Variable<String>(jsonEncode(prod.sinonimos)),
              Variable<String>(jsonEncode(prod.eans)),
              Variable<String>(prod.fotoUrl),
              Variable<String>(prod.miniaturaUrl),
              Variable<String>(_buildSearchText(prod)),
            ],
          );

          for (final al in prod.alocacoes) {
            await _db.customInsert(
              '''
              INSERT INTO cached_alocacoes (
                loja_id, produto_id, alocacao_id, posicao_id, posicao_codigo,
                corredor, lado, secao_id, secao_nome, tipo, dica
              ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
              ''',
              variables: [
                Variable<String>(manifest.lojaId),
                Variable<String>(prod.id),
                Variable<String>(al.id),
                Variable<String>(al.posicaoId),
                Variable<String>(al.posicaoCodigo),
                Variable<String>(al.corredor),
                Variable<String>(al.lado),
                Variable<String>(al.secaoId),
                Variable<String>(al.secaoNome),
                Variable<String>(al.tipo.wireName),
                Variable<String>(al.dica),
              ],
            );
          }
        }
      }

      // Politica LRU: mantem apenas as 5 Lojas acessadas mais recentemente
      await _db.customUpdate(
        '''
        DELETE FROM cached_stores
         WHERE loja_id NOT IN (
           SELECT loja_id
             FROM cached_stores
            ORDER BY last_accessed_at DESC, rowid DESC
            LIMIT ?1
         )
        ''',
        variables: [Variable<int>(maxLruCachedStores)],
      );
    });
  }

  @override
  Future<List<BuyerProduto>> searchProdutos({
    required String lojaId,
    String query = '',
    String? categoria,
    String? ean,
  }) async {
    final normalizedQuery = normalizeSearchText(query);
    final normalizedCategoria =
        categoria != null && categoria.trim().isNotEmpty
            ? normalizeSearchText(categoria)
            : null;
    final cleanEan = ean?.trim();

    final sql = StringBuffer(
      '''
      SELECT produto_id, codigo_interno, nome, marca, categoria,
             sinonimos_json, eans_json, foto_url, miniatura_url, search_text
        FROM cached_produtos
       WHERE loja_id = ?1
      ''',
    );
    final vars = <Variable<Object>>[Variable<String>(lojaId)];
    if (normalizedQuery.isNotEmpty) {
      final tokens =
          normalizedQuery.split(' ').where((t) => t.isNotEmpty).toList();
      for (final token in tokens) {
        vars.add(Variable<String>('%$token%'));
        sql.write(' AND search_text LIKE ?${vars.length}');
      }
    }
    sql.write(' ORDER BY nome ASC, codigo_interno ASC');

    final prodRows = await _db.customSelect(sql.toString(), variables: vars).get();
    final filteredRows = <QueryRow>[];
    for (final row in prodRows) {
      if (normalizedCategoria != null) {
        final rowCat = normalizeSearchText(row.readNullable<String>('categoria') ?? '');
        if (rowCat != normalizedCategoria) continue;
      }
      if (cleanEan != null && cleanEan.isNotEmpty) {
        final eans = (jsonDecode(row.read<String>('eans_json')) as List<dynamic>)
            .cast<String>();
        if (!eans.contains(cleanEan)) continue;
      }
      filteredRows.add(row);
    }

    if (filteredRows.isEmpty) return const [];

    final alocRows = await _db.customSelect(
      '''
      SELECT produto_id, alocacao_id, posicao_id, posicao_codigo,
             corredor, lado, secao_id, secao_nome, tipo, dica
        FROM cached_alocacoes
       WHERE loja_id = ?1
       ORDER BY CASE WHEN tipo = 'principal' THEN 0 ELSE 1 END, posicao_codigo ASC
      ''',
      variables: [Variable<String>(lojaId)],
    ).get();

    final alocsByProd = <String, List<BuyerAlocacao>>{};
    for (final ar in alocRows) {
      final pid = ar.read<String>('produto_id');
      alocsByProd.putIfAbsent(pid, () => []).add(
            BuyerAlocacao(
              id: ar.read<String>('alocacao_id'),
              posicaoId: ar.read<String>('posicao_id'),
              posicaoCodigo: ar.read<String>('posicao_codigo'),
              corredor: ar.read<String>('corredor'),
              lado: ar.read<String>('lado'),
              secaoId: ar.readNullable<String>('secao_id'),
              secaoNome: ar.readNullable<String>('secao_nome'),
              tipo: alocacaoTipoFromWire(ar.read<String>('tipo')),
              dica: ar.readNullable<String>('dica'),
            ),
          );
    }

    return [
      for (final row in filteredRows)
        BuyerProduto(
          id: row.read<String>('produto_id'),
          codigoInterno: row.read<String>('codigo_interno'),
          nome: row.read<String>('nome'),
          marca: row.readNullable<String>('marca'),
          categoria: row.readNullable<String>('categoria'),
          sinonimos: (jsonDecode(row.read<String>('sinonimos_json')) as List<dynamic>)
              .cast<String>(),
          eans: (jsonDecode(row.read<String>('eans_json')) as List<dynamic>)
              .cast<String>(),
          fotoUrl: row.readNullable<String>('foto_url'),
          miniaturaUrl: row.readNullable<String>('miniatura_url'),
          alocacoes: alocsByProd[row.read<String>('produto_id')] ?? const [],
        ),
    ];
  }

  @override
  Future<List<String>> listCategories(String lojaId) async {
    final rows = await _db.customSelect(
      '''
      SELECT DISTINCT categoria
        FROM cached_produtos
       WHERE loja_id = ?1 AND categoria IS NOT NULL AND TRIM(categoria) <> ''
       ORDER BY categoria ASC
      ''',
      variables: [Variable<String>(lojaId)],
    ).get();
    return [for (final r in rows) r.read<String>('categoria')];
  }

  @override
  Future<CachedMediaPayload?> getCachedMedia({
    required String lojaId,
    required String produtoId,
    required String variant,
  }) async {
    final rows = await _db.customSelect(
      '''
      SELECT content_type, bytes
        FROM cached_media
       WHERE loja_id = ?1 AND produto_id = ?2 AND variant = ?3
       LIMIT 1
      ''',
      variables: [
        Variable<String>(lojaId),
        Variable<String>(produtoId),
        Variable<String>(variant),
      ],
    ).get();
    if (rows.isEmpty) return null;
    final row = rows.first;
    return CachedMediaPayload(
      bytes: row.read<Uint8List>('bytes'),
      contentType: row.read<String>('content_type'),
      fromCache: true,
    );
  }

  @override
  Future<void> saveMedia({
    required String lojaId,
    required String produtoId,
    required String variant,
    required String contentType,
    required Uint8List bytes,
    required int nowMs,
  }) async {
    await _db.customInsert(
      '''
      INSERT INTO cached_media (
        loja_id, produto_id, variant, content_type, bytes, updated_at
      ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
      ON CONFLICT (loja_id, produto_id, variant) DO UPDATE SET
        content_type = excluded.content_type,
        bytes = excluded.bytes,
        updated_at = excluded.updated_at
      ''',
      variables: [
        Variable<String>(lojaId),
        Variable<String>(produtoId),
        Variable<String>(variant),
        Variable<String>(contentType),
        Variable<Uint8List>(bytes),
        Variable<int>(nowMs),
      ],
    );
  }

  @override
  Future<void> clearAllCache() async {
    await _db.transaction(() async {
      await _db.customUpdate('DELETE FROM cached_media');
      await _db.customUpdate('DELETE FROM cached_alocacoes');
      await _db.customUpdate('DELETE FROM cached_produtos');
      await _db.customUpdate('DELETE FROM cached_stores');
    });
  }

  @override
  Future<void> close() => _db.close();
}

/// Fallback puro em memoria usado apenas na Web caso SQLite nativo nao esteja disponivel.
class _WebMemoryStorageDriver implements _LocalStorageDriver {
  final Map<String, ({StoreManifest manifest, PlantaSnapshotPayload planta, List<BuyerProduto> produtos, int lastAccessedAt})>
      _stores = {};
  final Map<String, ({String contentType, Uint8List bytes})> _media = {};

  @override
  Future<CachedStoreData?> getCachedStore(String lojaId) async {
    final entry = _stores[lojaId];
    if (entry == null) return null;
    return CachedStoreData(
      manifest: entry.manifest,
      planta: entry.planta,
      produtosCount: entry.produtos.length,
      lastAccessedAt: DateTime.fromMillisecondsSinceEpoch(
        entry.lastAccessedAt,
        isUtc: true,
      ),
    );
  }

  @override
  Future<List<CachedStoreData>> listCachedStores() async {
    final entries = _stores.values.toList()
      ..sort((a, b) => b.lastAccessedAt.compareTo(a.lastAccessedAt));
    return [
      for (final e in entries)
        CachedStoreData(
          manifest: e.manifest,
          planta: e.planta,
          produtosCount: e.produtos.length,
          lastAccessedAt: DateTime.fromMillisecondsSinceEpoch(
            e.lastAccessedAt,
            isUtc: true,
          ),
        ),
    ];
  }

  @override
  Future<void> touchStore(String lojaId, int nowMs) async {
    final e = _stores[lojaId];
    if (e == null) return;
    _stores[lojaId] = (
      manifest: e.manifest,
      planta: e.planta,
      produtos: e.produtos,
      lastAccessedAt: nowMs,
    );
  }

  @override
  Future<void> saveSyncedStore({
    required StoreManifest manifest,
    required PlantaSnapshotPayload planta,
    required List<BuyerProduto>? produtosToReplace,
    required int nowMs,
    bool Function()? testFailMidTransaction,
  }) async {
    final prevProdutos = _stores[manifest.lojaId]?.produtos ?? const [];
    if (testFailMidTransaction != null && testFailMidTransaction()) {
      throw StateError('Falha simulada');
    }
    _stores[manifest.lojaId] = (
      manifest: manifest,
      planta: planta,
      produtos: produtosToReplace ?? prevProdutos,
      lastAccessedAt: nowMs,
    );
    if (_stores.length > maxLruCachedStores) {
      final sorted = _stores.entries.toList()
        ..sort((a, b) => b.value.lastAccessedAt.compareTo(a.value.lastAccessedAt));
      for (final removed in sorted.skip(maxLruCachedStores)) {
        _stores.remove(removed.key);
        _media.removeWhere((k, _) => k.startsWith('${removed.key}:'));
      }
    }
  }

  @override
  Future<List<BuyerProduto>> searchProdutos({
    required String lojaId,
    String query = '',
    String? categoria,
    String? ean,
  }) async {
    final entry = _stores[lojaId];
    if (entry == null) return const [];
    final qNorm = normalizeSearchText(query);
    final tokens = qNorm.isEmpty
        ? const <String>[]
        : qNorm.split(' ').where((t) => t.isNotEmpty).toList();
    final catNorm =
        categoria != null && categoria.trim().isNotEmpty
            ? normalizeSearchText(categoria)
            : null;
    final cleanEan = ean?.trim();

    return [
      for (final p in entry.produtos)
        if ((tokens.isEmpty ||
                tokens.every((t) => _buildSearchText(p).contains(t))) &&
            (catNorm == null || normalizeSearchText(p.categoria ?? '') == catNorm) &&
            (cleanEan == null || cleanEan.isEmpty || p.eans.contains(cleanEan)))
          p,
    ];
  }

  @override
  Future<List<String>> listCategories(String lojaId) async {
    final entry = _stores[lojaId];
    if (entry == null) return const [];
    final cats = <String>{
      for (final p in entry.produtos)
        if (p.categoria != null && p.categoria!.trim().isNotEmpty) p.categoria!,
    }.toList()
      ..sort();
    return cats;
  }

  @override
  Future<CachedMediaPayload?> getCachedMedia({
    required String lojaId,
    required String produtoId,
    required String variant,
  }) async {
    final hit = _media['$lojaId:$produtoId:$variant'];
    if (hit == null) return null;
    return CachedMediaPayload(
      bytes: hit.bytes,
      contentType: hit.contentType,
      fromCache: true,
    );
  }

  @override
  Future<void> saveMedia({
    required String lojaId,
    required String produtoId,
    required String variant,
    required String contentType,
    required Uint8List bytes,
    required int nowMs,
  }) async {
    if (!_stores.containsKey(lojaId)) return;
    _media['$lojaId:$produtoId:$variant'] = (
      contentType: contentType,
      bytes: bytes,
    );
  }

  @override
  Future<void> clearAllCache() async {
    _stores.clear();
    _media.clear();
  }

  @override
  Future<void> close() async {}
}

/// Repositorio offline-first da `Loja` (`drift` SQLite, sync atomico, LRU 5 Lojas e busca local).
class StoreLocalRepository {
  StoreLocalRepository._(
    this._driver, {
    required this.manifestTimeout,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  factory StoreLocalRepository.inMemory({
    Duration manifestTimeout = const Duration(seconds: 3),
    DateTime Function()? clock,
  }) {
    final exec = createMemoryQueryExecutor();
    final _LocalStorageDriver driver = exec != null
        ? _DriftStorageDriver(WayfinderLocalDb(exec))
        : _WebMemoryStorageDriver();
    return StoreLocalRepository._(
      driver,
      manifestTimeout: manifestTimeout,
      clock: clock,
    );
  }

  static Future<StoreLocalRepository> openPersistent({
    String dbFileName = 'wayfinder_offline.sqlite',
    String? directoryPath,
    Duration manifestTimeout = const Duration(seconds: 3),
    DateTime Function()? clock,
  }) async {
    final exec = createPersistentQueryExecutor(
      dbFileName: dbFileName,
      directoryPath: directoryPath,
    );
    final _LocalStorageDriver driver = exec != null
        ? _DriftStorageDriver(WayfinderLocalDb(exec))
        : _WebMemoryStorageDriver();
    return StoreLocalRepository._(
      driver,
      manifestTimeout: manifestTimeout,
      clock: clock,
    );
  }

  final _LocalStorageDriver _driver;
  final Duration manifestTimeout;
  final DateTime Function() _clock;

  Future<StoreSyncOutcome> syncStore({
    required String lojaId,
    required BuyerSyncApiClient apiClient,
    bool Function()? testFailMidTransaction,
  }) async {
    final existing = await _driver.getCachedStore(lojaId);

    StoreManifest manifest;
    try {
      manifest = await apiClient.getManifest(lojaId: lojaId).timeout(manifestTimeout);
    } on Object catch (_) {
      if (existing != null) {
        final nowMs = _clock().millisecondsSinceEpoch;
        await _driver.touchStore(lojaId, nowMs);
        final refreshed = await _driver.getCachedStore(lojaId);
        return StoreSyncOutcome(
          store: refreshed ?? existing,
          fromOfflineCache: true,
          updatedPlanta: false,
          updatedCatalogo: false,
        );
      }
      rethrow;
    }

    final needsPlanta =
        existing == null ||
        existing.manifest.versaoPlanta != manifest.versaoPlanta ||
        existing.manifest.hashPlanta != manifest.hashPlanta;
    final needsCatalogo =
        existing == null ||
        existing.manifest.versaoCatalogo != manifest.versaoCatalogo;

    if (!needsPlanta && !needsCatalogo) {
      final nowMs = _clock().millisecondsSinceEpoch;
      await _driver.touchStore(lojaId, nowMs);
      final refreshed = await _driver.getCachedStore(lojaId);
      return StoreSyncOutcome(
        store: refreshed ?? existing,
        fromOfflineCache: false,
        updatedPlanta: false,
        updatedCatalogo: false,
      );
    }

    final plantaFuture = needsPlanta
        ? apiClient.getPlantaSnapshot(lojaId: lojaId)
        : Future.value(existing.planta);
    final catalogoFuture = needsCatalogo
        ? apiClient.getCatalogoSnapshot(lojaId: lojaId)
        : Future<CatalogoSnapshotPayload?>.value(null);

    final results = await Future.wait([plantaFuture, catalogoFuture]);
    final plantaPayload = results[0] as PlantaSnapshotPayload;
    final catalogoPayload = results[1] as CatalogoSnapshotPayload?;

    final nowMs = _clock().millisecondsSinceEpoch;
    await _driver.saveSyncedStore(
      manifest: manifest,
      planta: plantaPayload,
      produtosToReplace: catalogoPayload?.produtos,
      nowMs: nowMs,
      testFailMidTransaction: testFailMidTransaction,
    );

    final stored = await _driver.getCachedStore(lojaId);
    return StoreSyncOutcome(
      store: stored!,
      fromOfflineCache: false,
      updatedPlanta: needsPlanta,
      updatedCatalogo: needsCatalogo,
    );
  }

  Future<CachedStoreData?> getCachedStore(String lojaId) =>
      _driver.getCachedStore(lojaId);

  Future<List<CachedStoreData>> listCachedStores() => _driver.listCachedStores();

  Future<List<BuyerProduto>> searchProdutos({
    required String lojaId,
    String query = '',
    String? categoria,
    String? ean,
  }) =>
      _driver.searchProdutos(
        lojaId: lojaId,
        query: query,
        categoria: categoria,
        ean: ean,
      );

  Future<List<String>> listCategories(String lojaId) =>
      _driver.listCategories(lojaId);

  Future<CachedMediaPayload?> loadMediaOnDemand({
    required String lojaId,
    required String produtoId,
    required String variant,
    required String? mediaUrl,
    required BuyerSyncApiClient apiClient,
  }) async {
    final cached = await _driver.getCachedMedia(
      lojaId: lojaId,
      produtoId: produtoId,
      variant: variant,
    );
    if (cached != null) return cached;
    if (mediaUrl == null || mediaUrl.trim().isEmpty) return null;

    try {
      final downloaded = await apiClient.downloadMedia(
        relativeOrAbsoluteUrl: mediaUrl,
      );
      await _driver.saveMedia(
        lojaId: lojaId,
        produtoId: produtoId,
        variant: variant,
        contentType: downloaded.contentType,
        bytes: downloaded.bytes,
        nowMs: _clock().millisecondsSinceEpoch,
      );
      return CachedMediaPayload(
        bytes: downloaded.bytes,
        contentType: downloaded.contentType,
        fromCache: false,
      );
    } on Object catch (_) {
      return null;
    }
  }

  Future<void> clearAllCache() => _driver.clearAllCache();

  Future<void> close() => _driver.close();
}
