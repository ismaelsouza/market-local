import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { PostgresDatabase } from "../src/infra/database.js";
import { S3ObjectStorage } from "../src/infra/object-storage.js";
import type { StructuredLogEntry } from "../src/observability/logger.js";

describe("GET /health", () => {
  const cleanups: Array<() => Promise<void>> = [];

  afterEach(async () => {
    while (cleanups.length > 0) {
      const cleanup = cleanups.pop();
      if (cleanup) {
        await cleanup();
      }
    }
  });

  it("retorna 200 com PostgreSQL e S3 ativos e emite log JSON estruturado", async () => {
    const database = new PostgresDatabase(
      "postgresql://market_local:market_local_dev@127.0.0.1:5432/market_local",
    );
    cleanups.push(() => database.close());

    const objectStorage = new S3ObjectStorage({
      endpoint: "http://127.0.0.1:9000",
      region: "us-east-1",
      bucket: "market-local-media",
      accessKeyId: "market_local",
      secretAccessKey: "market_local_dev_secret",
    });

    const logs: StructuredLogEntry[] = [];
    const app = buildApp({
      database,
      objectStorage,
      logSink: (entry) => logs.push(entry),
    });
    cleanups.push(() => app.close());

    const response = await app.inject({
      method: "GET",
      url: "/health",
      headers: {
        "x-rede-id": "rede-horizonte",
        "x-loja-id": "loja-centro",
      },
    });

    expect(response.statusCode).toBe(200);
    const requestId = response.headers["x-request-id"];
    expect(typeof requestId).toBe("string");
    expect(String(requestId).length).toBeGreaterThan(0);

    expect(response.json()).toEqual({
      status: "ok",
      checks: {
        database: "ok",
        object_storage: "ok",
      },
    });

    const healthLog = logs.find((entry) => entry.url === "/health");
    expect(healthLog).toBeDefined();
    expect(healthLog?.request_id).toBe(requestId);
    expect(healthLog?.rede_id).toBe("rede-horizonte");
    expect(healthLog?.loja_id).toBe("loja-centro");
    expect(healthLog?.status_code).toBe(200);
    expect(healthLog?.latency_ms).toBeGreaterThanOrEqual(0);
  });

  it("retorna 503 degraded quando a conexao com PostgreSQL falha", async () => {
    const unreachableDatabase = new PostgresDatabase(
      "postgresql://market_local:market_local_dev@127.0.0.1:1/market_local",
    );
    cleanups.push(() => unreachableDatabase.close());

    const objectStorage = new S3ObjectStorage({
      endpoint: "http://127.0.0.1:9000",
      region: "us-east-1",
      bucket: "market-local-media",
      accessKeyId: "market_local",
      secretAccessKey: "market_local_dev_secret",
    });

    const logs: StructuredLogEntry[] = [];
    const app = buildApp({
      database: unreachableDatabase,
      objectStorage,
      logSink: (entry) => logs.push(entry),
    });
    cleanups.push(() => app.close());

    const response = await app.inject({
      method: "GET",
      url: "/health",
    });

    expect(response.statusCode).toBe(503);
    expect(response.json()).toEqual({
      status: "degraded",
      checks: {
        database: "error",
        object_storage: "ok",
      },
    });
    expect(logs[0]?.level).toBe("error");
    expect(logs[0]?.status_code).toBe(503);
  });
});
