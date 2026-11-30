import { S3ObjectStorage } from "../../src/infra/object-storage.js";
import type { DatabaseClient } from "../../src/infra/database.js";
import type { JwtConfig } from "../../src/auth/tokens.js";

export const TEST_DB_URL =
  "postgresql://market_local:market_local_dev@127.0.0.1:5432/market_local";

export const TEST_JWT_CONFIG: JwtConfig = {
  secret: "market-local-test-jwt-secret-change-in-prod-32chars",
  accessTtlSeconds: 900,
  refreshTtlSeconds: 604800,
};

export function createTestObjectStorage(): S3ObjectStorage {
  return new S3ObjectStorage({
    endpoint: "http://127.0.0.1:9000",
    region: "us-east-1",
    bucket: "market-local-media",
    accessKeyId: "market_local",
    secretAccessKey: "market_local_dev_secret",
  });
}

export async function truncateAdminTables(db: DatabaseClient): Promise<void> {
  await db.query(
    "TRUNCATE outbox_eventos, catalogo_versoes, loja_produtos, alocacoes, produto_eans, produtos, loja_ancora_codigos, posicoes, planta_versoes, plantas, refresh_tokens, operador_lojas, admin_accounts, lojas, redes RESTART IDENTITY CASCADE",
  );
}
