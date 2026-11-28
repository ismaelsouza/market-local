import { describe, expect, it } from "vitest";
import { parseEnv } from "../src/config/env.js";

describe("parseEnv", () => {
  it("carrega configuracao valida usando porta padrao 3333", () => {
    const result = parseEnv({
      DATABASE_URL: "postgresql://market_local:dev@127.0.0.1:5432/market_local",
      S3_ENDPOINT: "http://127.0.0.1:9000",
      S3_REGION: "us-east-1",
      S3_BUCKET: "market-local-media",
      S3_ACCESS_KEY_ID: "market_local",
      S3_SECRET_ACCESS_KEY: "market_local_dev_secret",
    });

    expect(result).toEqual({
      success: true,
      data: {
        port: 3333,
        databaseUrl: "postgresql://market_local:dev@127.0.0.1:5432/market_local",
        s3: {
          endpoint: "http://127.0.0.1:9000",
          region: "us-east-1",
          bucket: "market-local-media",
          accessKeyId: "market_local",
          secretAccessKey: "market_local_dev_secret",
        },
      },
    });
  });

  it("rejeita ambiente sem DATABASE_URL obrigatoria", () => {
    const result = parseEnv({
      S3_ENDPOINT: "http://127.0.0.1:9000",
      S3_REGION: "us-east-1",
      S3_BUCKET: "market-local-media",
      S3_ACCESS_KEY_ID: "market_local",
      S3_SECRET_ACCESS_KEY: "market_local_dev_secret",
    });

    expect(result.success).toBe(false);
  });
});
