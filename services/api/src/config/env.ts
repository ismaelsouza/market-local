import * as v from "valibot";
import type { ObjectStorageConfig } from "../infra/object-storage.js";
import { err, ok, type Result } from "../types/result.js";

export type ApiConfig = {
  port: number;
  databaseUrl: string;
  s3: ObjectStorageConfig;
};

const NonEmptyStringSchema = v.pipe(v.string(), v.trim(), v.minLength(1));

const EnvSchema = v.object({
  PORT: v.optional(
    v.pipe(
      v.string(),
      v.transform((raw) => Number(raw)),
      v.number(),
      v.integer(),
      v.minValue(1),
      v.maxValue(65535),
    ),
    "3333",
  ),
  DATABASE_URL: NonEmptyStringSchema,
  S3_ENDPOINT: NonEmptyStringSchema,
  S3_REGION: NonEmptyStringSchema,
  S3_BUCKET: NonEmptyStringSchema,
  S3_ACCESS_KEY_ID: NonEmptyStringSchema,
  S3_SECRET_ACCESS_KEY: NonEmptyStringSchema,
});

export function parseEnv(
  env: Record<string, string | undefined>,
): Result<ApiConfig, string> {
  const parsed = v.safeParse(EnvSchema, env);
  if (!parsed.success) {
    const firstIssue = parsed.issues[0];
    return err(firstIssue?.message ?? "Configuracao de ambiente invalida");
  }

  return ok({
    port: parsed.output.PORT,
    databaseUrl: parsed.output.DATABASE_URL,
    s3: {
      endpoint: parsed.output.S3_ENDPOINT,
      region: parsed.output.S3_REGION,
      bucket: parsed.output.S3_BUCKET,
      accessKeyId: parsed.output.S3_ACCESS_KEY_ID,
      secretAccessKey: parsed.output.S3_SECRET_ACCESS_KEY,
    },
  });
}
