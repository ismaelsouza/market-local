import 'package:drift/drift.dart';

/// Banco SQLite offline (`drift`) sem geracao de codigo (`build_runner`).
class WayfinderLocalDb extends GeneratedDatabase {
  WayfinderLocalDb(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  static const String _createOutboxTableSql = '''
    CREATE TABLE IF NOT EXISTS outbox_events (
      idempotency_key TEXT PRIMARY KEY,
      loja_id TEXT NOT NULL,
      tipo TEXT NOT NULL,
      produto_id TEXT NULL,
      termo_busca TEXT NULL,
      payload_json TEXT NOT NULL,
      occurred_at TEXT NOT NULL
    )
  ''';

  static const String _createOutboxIndexSql = '''
    CREATE INDEX IF NOT EXISTS idx_outbox_events_loja
      ON outbox_events (loja_id, occurred_at)
  ''';

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await customStatement('''
            CREATE TABLE IF NOT EXISTS cached_stores (
              loja_id TEXT PRIMARY KEY,
              rede_id TEXT NOT NULL,
              rede_nome TEXT NOT NULL,
              rede_slug TEXT NOT NULL,
              loja_codigo TEXT NOT NULL,
              loja_nome TEXT NOT NULL,
              latitude REAL NULL,
              longitude REAL NULL,
              versao_planta INTEGER NOT NULL,
              versao_catalogo INTEGER NOT NULL,
              hash_planta TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              georref_json TEXT NULL,
              planta_json TEXT NOT NULL,
              posicoes_json TEXT NOT NULL,
              last_accessed_at INTEGER NOT NULL
            )
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS cached_produtos (
              loja_id TEXT NOT NULL REFERENCES cached_stores(loja_id) ON DELETE CASCADE,
              produto_id TEXT NOT NULL,
              codigo_interno TEXT NOT NULL,
              nome TEXT NOT NULL,
              marca TEXT NULL,
              categoria TEXT NULL,
              sinonimos_json TEXT NOT NULL,
              eans_json TEXT NOT NULL,
              foto_url TEXT NULL,
              miniatura_url TEXT NULL,
              search_text TEXT NOT NULL,
              PRIMARY KEY (loja_id, produto_id)
            )
          ''');

          await customStatement('''
            CREATE INDEX IF NOT EXISTS idx_cached_produtos_loja_cat
              ON cached_produtos (loja_id, categoria)
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS cached_alocacoes (
              loja_id TEXT NOT NULL,
              produto_id TEXT NOT NULL,
              alocacao_id TEXT NOT NULL,
              posicao_id TEXT NOT NULL,
              posicao_codigo TEXT NOT NULL,
              corredor TEXT NOT NULL,
              lado TEXT NOT NULL,
              secao_id TEXT NULL,
              secao_nome TEXT NULL,
              tipo TEXT NOT NULL,
              dica TEXT NULL,
              PRIMARY KEY (loja_id, produto_id, alocacao_id),
              FOREIGN KEY (loja_id, produto_id)
                REFERENCES cached_produtos(loja_id, produto_id)
                ON DELETE CASCADE
            )
          ''');

          await customStatement('''
            CREATE TABLE IF NOT EXISTS cached_media (
              loja_id TEXT NOT NULL REFERENCES cached_stores(loja_id) ON DELETE CASCADE,
              produto_id TEXT NOT NULL,
              variant TEXT NOT NULL,
              content_type TEXT NOT NULL,
              bytes BLOB NOT NULL,
              updated_at INTEGER NOT NULL,
              PRIMARY KEY (loja_id, produto_id, variant)
            )
          ''');

          await customStatement(_createOutboxTableSql);
          await customStatement(_createOutboxIndexSql);
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await customStatement(_createOutboxTableSql);
            await customStatement(_createOutboxIndexSql);
          }
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
