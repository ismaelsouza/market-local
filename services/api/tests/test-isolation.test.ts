import { describe, expect, it } from "vitest";
import {
  DEFAULT_TEST_DB_URL,
  DEFAULT_TEST_S3_BUCKET,
  resolveTestBucketName,
  resolveTestDatabaseUrl,
  TEST_DB_URL,
  TEST_S3_BUCKET,
} from "./helpers/test-context.js";

describe("Isolamento de banco e armazenamento nos testes", () => {
  it("aponta TEST_DB_URL e TEST_S3_BUCKET para recursos exclusivos de teste", () => {
    expect(TEST_DB_URL.endsWith("/market_local_test")).toBe(true);
    expect(TEST_DB_URL.endsWith("/market_local")).toBe(false);
    expect(TEST_S3_BUCKET).toBe("market-local-media-test");
  });

  it("usa os defaults *_test quando variaveis de ambiente estao ausentes ou vazias", () => {
    expect(resolveTestDatabaseUrl(undefined)).toBe(DEFAULT_TEST_DB_URL);
    expect(resolveTestDatabaseUrl("   ")).toBe(DEFAULT_TEST_DB_URL);
    expect(resolveTestBucketName(undefined)).toBe(DEFAULT_TEST_S3_BUCKET);
    expect(resolveTestBucketName("   ")).toBe(DEFAULT_TEST_S3_BUCKET);
  });

  it("recusa URL de banco cujo nome nao termina em _test", () => {
    expect(() =>
      resolveTestDatabaseUrl(
        "postgresql://market_local:market_local_dev@127.0.0.1:5432/market_local",
      ),
    ).toThrow(/_test/);
  });

  it("aceita URL de banco customizada terminada em _test", () => {
    const customUrl =
      "postgresql://market_local:market_local_dev@127.0.0.1:5432/custom_ci_test";
    expect(resolveTestDatabaseUrl(customUrl)).toBe(customUrl);
  });

  it("recusa bucket S3 sem sufixo -test", () => {
    expect(() => resolveTestBucketName("market-local-media")).toThrow(/-test/);
  });
});
