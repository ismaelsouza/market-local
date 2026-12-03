import {
  S3ObjectStorage,
  type ObjectStorageConfig,
} from "../../src/infra/object-storage.js";
import type { DatabaseClient } from "../../src/infra/database.js";
import type { JwtConfig } from "../../src/auth/tokens.js";

export const DEFAULT_TEST_DB_URL =
  "postgresql://market_local:market_local_dev@127.0.0.1:5432/market_local_test";

export const DEFAULT_TEST_S3_BUCKET = "market-local-media-test";

export function resolveTestDatabaseUrl(rawUrl?: string): string {
  const candidate = rawUrl?.trim();
  if (!candidate) {
    return DEFAULT_TEST_DB_URL;
  }

  const parsed = new URL(candidate);
  const dbName = parsed.pathname.replace(/^\//, "");
  if (!/^[a-z0-9_]+$/.test(dbName) || !dbName.endsWith("_test")) {
    throw new Error(
      `Banco de testes invalido ("${dbName}"): o nome do banco deve usar [a-z0-9_] e terminar com _test para proteger o banco principal.`,
    );
  }

  return candidate;
}

export function resolveTestBucketName(rawBucket?: string): string {
  const candidate = rawBucket?.trim();
  if (!candidate) {
    return DEFAULT_TEST_S3_BUCKET;
  }

  if (!/^[a-z0-9-]+$/.test(candidate) || !candidate.endsWith("-test")) {
    throw new Error(
      `Bucket S3 de testes invalido ("${candidate}"): o nome do bucket deve usar [a-z0-9-] e terminar com -test para proteger os objetos do ambiente DSV.`,
    );
  }

  return candidate;
}

export const TEST_DB_URL = resolveTestDatabaseUrl(
  process.env.TEST_DATABASE_URL,
);

export const TEST_S3_BUCKET = resolveTestBucketName(
  process.env.TEST_S3_BUCKET,
);

export const TEST_S3_CONFIG: ObjectStorageConfig = {
  endpoint: "http://127.0.0.1:9000",
  region: "us-east-1",
  bucket: TEST_S3_BUCKET,
  accessKeyId: "market_local",
  secretAccessKey: "market_local_dev_secret",
};

export const TEST_JWT_CONFIG: JwtConfig = {
  secret: "market-local-test-jwt-secret-change-in-prod-32chars",
  accessTtlSeconds: 900,
  refreshTtlSeconds: 604800,
};

export function createTestObjectStorage(): S3ObjectStorage {
  return new S3ObjectStorage(TEST_S3_CONFIG);
}

export async function truncateAdminTables(db: DatabaseClient): Promise<void> {
  await db.query(
    "TRUNCATE outbox_eventos, catalogo_versoes, loja_produtos, alocacoes, produto_eans, produtos, loja_ancora_codigos, posicoes, planta_versoes, plantas, refresh_tokens, operador_lojas, admin_accounts, lojas, redes RESTART IDENTITY CASCADE",
  );
}
