import {
  CreateBucketCommand,
  HeadBucketCommand,
  S3Client,
} from "@aws-sdk/client-s3";
import { Client } from "pg";
import { TEST_DB_URL, TEST_S3_CONFIG } from "./test-context.js";

function isPgDatabaseExistsError(error: unknown): boolean {
  return (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    error.code === "42P04"
  );
}

function isS3BucketExistsError(error: unknown): boolean {
  if (typeof error !== "object" || error === null) {
    return false;
  }
  const name = "name" in error ? String(error.name) : "";
  return name === "BucketAlreadyOwnedByYou" || name === "BucketAlreadyExists";
}

async function ensureTestDatabase(testDbUrl: string): Promise<void> {
  const parsed = new URL(testDbUrl);
  const dbName = parsed.pathname.replace(/^\//, "");
  if (!/^[a-z0-9_]+$/.test(dbName) || !dbName.endsWith("_test")) {
    throw new Error(
      `Banco de testes invalido ("${dbName}"): esperado sufixo _test.`,
    );
  }

  const adminUrl = new URL(parsed.toString());
  adminUrl.pathname = "/postgres";

  const client = new Client({ connectionString: adminUrl.toString() });
  await client.connect();
  try {
    const existing = await client.query(
      "SELECT 1 FROM pg_database WHERE datname = $1",
      [dbName],
    );
    if ((existing.rowCount ?? 0) === 0) {
      try {
        await client.query(`CREATE DATABASE "${dbName}"`);
      } catch (error: unknown) {
        if (!isPgDatabaseExistsError(error)) {
          throw error;
        }
      }
    }
  } finally {
    await client.end();
  }
}

async function ensureTestBucket(): Promise<void> {
  const client = new S3Client({
    endpoint: TEST_S3_CONFIG.endpoint,
    region: TEST_S3_CONFIG.region,
    forcePathStyle: true,
    credentials: {
      accessKeyId: TEST_S3_CONFIG.accessKeyId,
      secretAccessKey: TEST_S3_CONFIG.secretAccessKey,
    },
  });

  try {
    try {
      await client.send(new HeadBucketCommand({ Bucket: TEST_S3_CONFIG.bucket }));
    } catch {
      try {
        await client.send(
          new CreateBucketCommand({ Bucket: TEST_S3_CONFIG.bucket }),
        );
      } catch (error: unknown) {
        if (!isS3BucketExistsError(error)) {
          throw error;
        }
      }
    }
  } finally {
    client.destroy();
  }
}

export default async function setup(): Promise<void> {
  await ensureTestDatabase(TEST_DB_URL);
  await ensureTestBucket();
}
