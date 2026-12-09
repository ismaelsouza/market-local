import * as v from "valibot";
import type { JwtConfig } from "../auth/tokens.js";
import type { ObjectStorageConfig } from "../infra/object-storage.js";
import { err, ok, type Result } from "../types/result.js";

export type BootstrapAdminConfig = {
  email: string;
  password: string;
};

export type ApiConfig = {
  host: string;
  port: number;
  corsOrigin: string;
  databaseUrl: string;
  s3: ObjectStorageConfig;
  jwt: JwtConfig;
  bootstrapAdmin: BootstrapAdminConfig | null;
};

const NonEmptyStringSchema = v.pipe(v.string(), v.trim(), v.minLength(1));

const IntStringSchema = (fallback: string, maxValue?: number) => {
  const base = v.pipe(
    v.string(),
    v.transform((raw) => Number(raw)),
    v.number(),
    v.integer(),
    v.minValue(1),
  );
  return v.optional(
    maxValue === undefined ? base : v.pipe(base, v.maxValue(maxValue)),
    fallback,
  );
};

const EnvSchema = v.pipe(
  v.object({
    HOST: v.optional(NonEmptyStringSchema, "0.0.0.0"),
    PORT: IntStringSchema("3333", 65535),
    CORS_ORIGIN: v.optional(NonEmptyStringSchema, "*"),
    DATABASE_URL: NonEmptyStringSchema,
    S3_ENDPOINT: NonEmptyStringSchema,
    S3_REGION: NonEmptyStringSchema,
    S3_BUCKET: NonEmptyStringSchema,
    S3_ACCESS_KEY_ID: NonEmptyStringSchema,
    S3_SECRET_ACCESS_KEY: NonEmptyStringSchema,
    JWT_SECRET: v.pipe(v.string(), v.trim(), v.minLength(32)),
    JWT_ACCESS_TTL_SECONDS: IntStringSchema("900"),
    JWT_REFRESH_TTL_SECONDS: IntStringSchema("604800"),
    BOOTSTRAP_ADMIN_EMAIL: v.optional(v.pipe(v.string(), v.trim(), v.email())),
    BOOTSTRAP_ADMIN_PASSWORD: v.optional(v.pipe(v.string(), v.minLength(8))),
  }),
  v.check(
    (input) =>
      (input.BOOTSTRAP_ADMIN_EMAIL == null &&
        input.BOOTSTRAP_ADMIN_PASSWORD == null) ||
      (input.BOOTSTRAP_ADMIN_EMAIL != null &&
        input.BOOTSTRAP_ADMIN_PASSWORD != null),
    "BOOTSTRAP_ADMIN_EMAIL e BOOTSTRAP_ADMIN_PASSWORD devem ser informados juntos",
  ),
);

export function parseEnv(
  env: Record<string, string | undefined>,
): Result<ApiConfig, string> {
  const parsed = v.safeParse(EnvSchema, env);
  if (!parsed.success) {
    const firstIssue = parsed.issues[0];
    return err(firstIssue?.message ?? "Configuracao de ambiente invalida");
  }

  const bootstrapAdmin =
    parsed.output.BOOTSTRAP_ADMIN_EMAIL && parsed.output.BOOTSTRAP_ADMIN_PASSWORD
      ? {
          email: parsed.output.BOOTSTRAP_ADMIN_EMAIL,
          password: parsed.output.BOOTSTRAP_ADMIN_PASSWORD,
        }
      : null;

  return ok({
    host: parsed.output.HOST,
    port: parsed.output.PORT,
    corsOrigin: parsed.output.CORS_ORIGIN,
    databaseUrl: parsed.output.DATABASE_URL,
    s3: {
      endpoint: parsed.output.S3_ENDPOINT,
      region: parsed.output.S3_REGION,
      bucket: parsed.output.S3_BUCKET,
      accessKeyId: parsed.output.S3_ACCESS_KEY_ID,
      secretAccessKey: parsed.output.S3_SECRET_ACCESS_KEY,
    },
    jwt: {
      secret: parsed.output.JWT_SECRET,
      accessTtlSeconds: parsed.output.JWT_ACCESS_TTL_SECONDS,
      refreshTtlSeconds: parsed.output.JWT_REFRESH_TTL_SECONDS,
    },
    bootstrapAdmin,
  });
}
