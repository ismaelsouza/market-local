import { describe, expect, it } from "vitest";
import { parseEnv } from "../src/config/env.js";

const BASE_ENV = {
  DATABASE_URL: "postgresql://market_local:dev@127.0.0.1:5432/market_local",
  S3_ENDPOINT: "http://127.0.0.1:9000",
  S3_REGION: "us-east-1",
  S3_BUCKET: "market-local-media",
  S3_ACCESS_KEY_ID: "market_local",
  S3_SECRET_ACCESS_KEY: "market_local_dev_secret",
  JWT_SECRET: "market-local-dev-jwt-secret-change-in-prod-32chars",
};

describe("parseEnv", () => {
  it("carrega configuracao valida usando host e porta padrao, CORS e TTLs de JWT", () => {
    const result = parseEnv(BASE_ENV);

    expect(result).toEqual({
      success: true,
      data: {
        host: "0.0.0.0",
        port: 3333,
        corsOrigin: "*",
        databaseUrl: BASE_ENV.DATABASE_URL,
        s3: {
          endpoint: BASE_ENV.S3_ENDPOINT,
          region: BASE_ENV.S3_REGION,
          bucket: BASE_ENV.S3_BUCKET,
          accessKeyId: BASE_ENV.S3_ACCESS_KEY_ID,
          secretAccessKey: BASE_ENV.S3_SECRET_ACCESS_KEY,
        },
        jwt: {
          secret: BASE_ENV.JWT_SECRET,
          accessTtlSeconds: 900,
          refreshTtlSeconds: 604800,
        },
        bootstrapAdmin: null,
      },
    });
  });

  it("aceita configurar o host da API para loopback", () => {
    const result = parseEnv({ ...BASE_ENV, HOST: "127.0.0.1" });

    expect(result).toMatchObject({ success: true, data: { host: "127.0.0.1" } });
  });

  it("rejeita ambiente sem DATABASE_URL obrigatoria ou com JWT_SECRET curto", () => {
    const missingDb = parseEnv({
      ...BASE_ENV,
      DATABASE_URL: undefined,
    });
    expect(missingDb.success).toBe(false);

    const shortJwt = parseEnv({
      ...BASE_ENV,
      JWT_SECRET: "curto-demais",
    });
    expect(shortJwt.success).toBe(false);
  });
});
