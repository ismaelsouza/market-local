import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app.js";
import { AuthService } from "../src/auth/auth-service.js";
import { hashPassword } from "../src/auth/password.js";
import { issueAccessToken } from "../src/auth/tokens.js";
import { ADMIN_ROLES } from "../src/domain/roles.js";
import { firstRowOrThrow, PostgresDatabase } from "../src/infra/database.js";
import { runMigrations } from "../src/infra/migrations.js";
import {
  createTestObjectStorage,
  TEST_DB_URL,
  TEST_JWT_CONFIG,
  truncateAdminTables,
} from "./helpers/test-context.js";

describe("Autenticacao e rotacao de sessao", () => {
  let database: PostgresDatabase;
  const apps: FastifyInstance[] = [];

  beforeAll(async () => {
    database = new PostgresDatabase(TEST_DB_URL);
    await runMigrations(database);
  });

  afterEach(async () => {
    while (apps.length > 0) {
      const app = apps.pop();
      if (app) {
        await app.close();
      }
    }
    await truncateAdminTables(database);
  });

  afterAll(async () => {
    await database.close();
  });

  async function seedPlatformAdmin(email: string, plainPassword: string) {
    const passwordHash = await hashPassword(plainPassword);
    const result = await database.query<{ id: string; password_hash: string }>(
      `INSERT INTO admin_accounts (email, password_hash, role, rede_id)
       VALUES ($1, $2, $3, NULL)
       RETURNING id, password_hash`,
      [email, passwordHash, ADMIN_ROLES.ADMIN_PLATAFORMA],
    );
    return firstRowOrThrow(result.rows, "seedPlatformAdmin");
  }

  function createTestApp() {
    const app = buildApp({
      database,
      objectStorage: createTestObjectStorage(),
      jwt: TEST_JWT_CONFIG,
      corsOrigin: "http://localhost:8080",
    });
    apps.push(app);
    return app;
  }

  it("realiza login com bcrypt no banco, autentica GET /auth/me e rejeita senha ou JWT expirado", async () => {
    const seeded = await seedPlatformAdmin(
      "plataforma@marketlocal.dev",
      "SenhaForte#2026",
    );
    expect(seeded.password_hash.startsWith("$2")).toBe(true);
    expect(seeded.password_hash).not.toContain("SenhaForte#2026");

    const app = createTestApp();

    const badLogin = await app.inject({
      method: "POST",
      url: "/auth/login",
      payload: {
        email: "plataforma@marketlocal.dev",
        password: "SenhaErrada",
      },
    });
    expect(badLogin.statusCode).toBe(401);

    const loginRes = await app.inject({
      method: "POST",
      url: "/auth/login",
      payload: {
        email: "plataforma@marketlocal.dev",
        password: "SenhaForte#2026",
      },
    });
    expect(loginRes.statusCode).toBe(200);

    const body = loginRes.json<{
      access_token: string;
      refresh_token: string;
      account: {
        id: string;
        email: string;
        role: string;
        rede_id: string | null;
        loja_ids: string[];
      };
    }>();
    expect(body.access_token.length).toBeGreaterThan(20);
    expect(body.refresh_token.length).toBeGreaterThan(20);
    expect(body.account).toEqual({
      id: seeded.id,
      email: "plataforma@marketlocal.dev",
      role: ADMIN_ROLES.ADMIN_PLATAFORMA,
      rede_id: null,
      loja_ids: [],
    });

    const meRes = await app.inject({
      method: "GET",
      url: "/auth/me",
      headers: {
        authorization: `Bearer ${body.access_token}`,
      },
    });
    expect(meRes.statusCode).toBe(200);
    expect(meRes.json()).toEqual(body.account);

    const unauthMe = await app.inject({ method: "GET", url: "/auth/me" });
    expect(unauthMe.statusCode).toBe(401);

    const expiredToken = await issueAccessToken(body.account, {
      ...TEST_JWT_CONFIG,
      accessTtlSeconds: -10,
    });
    const expiredRes = await app.inject({
      method: "GET",
      url: "/auth/me",
      headers: {
        authorization: `Bearer ${expiredToken}`,
      },
    });
    expect(expiredRes.statusCode).toBe(401);
  });

  it("gira refresh token e revoga toda a familia em caso de reuso", async () => {
    await seedPlatformAdmin("rotacao@marketlocal.dev", "SenhaRotacao#2026");
    const app = createTestApp();

    const loginRes = await app.inject({
      method: "POST",
      url: "/auth/login",
      payload: {
        email: "rotacao@marketlocal.dev",
        password: "SenhaRotacao#2026",
      },
    });
    const firstRefresh = loginRes.json<{ refresh_token: string }>().refresh_token;

    const rotatedRes = await app.inject({
      method: "POST",
      url: "/auth/refresh",
      payload: { refresh_token: firstRefresh },
    });
    expect(rotatedRes.statusCode).toBe(200);
    const secondRefresh = rotatedRes.json<{ refresh_token: string }>().refresh_token;
    expect(secondRefresh).not.toBe(firstRefresh);

    const reuseRes = await app.inject({
      method: "POST",
      url: "/auth/refresh",
      payload: { refresh_token: firstRefresh },
    });
    expect(reuseRes.statusCode).toBe(401);

    const revokedDescendantRes = await app.inject({
      method: "POST",
      url: "/auth/refresh",
      payload: { refresh_token: secondRefresh },
    });
    expect(revokedDescendantRes.statusCode).toBe(401);
  });

  it("revoga refresh token no logout e responde preflight CORS", async () => {
    await seedPlatformAdmin("logout@marketlocal.dev", "SenhaLogout#2026");
    const app = createTestApp();

    const preflightRes = await app.inject({
      method: "OPTIONS",
      url: "/auth/login",
      headers: {
        origin: "http://localhost:8080",
        "access-control-request-method": "POST",
        "access-control-request-headers": "authorization,content-type",
      },
    });
    expect(preflightRes.statusCode).toBe(204);
    expect(preflightRes.headers["access-control-allow-origin"]).toBe(
      "http://localhost:8080",
    );
    expect(preflightRes.headers["access-control-allow-headers"]).toContain(
      "Authorization",
    );

    const loginRes = await app.inject({
      method: "POST",
      url: "/auth/login",
      payload: {
        email: "logout@marketlocal.dev",
        password: "SenhaLogout#2026",
      },
    });
    const { refresh_token: refreshToken } = loginRes.json<{
      refresh_token: string;
    }>();

    const logoutRes = await app.inject({
      method: "POST",
      url: "/auth/logout",
      payload: { refresh_token: refreshToken },
    });
    expect(logoutRes.statusCode).toBe(204);

    const refreshAfterLogout = await app.inject({
      method: "POST",
      url: "/auth/refresh",
      payload: { refresh_token: refreshToken },
    });
    expect(refreshAfterLogout.statusCode).toBe(401);
  });

  it("semeia Admin da Plataforma inicial de forma idempotente", async () => {
    const authService = new AuthService(database, TEST_JWT_CONFIG);
    await authService.ensureBootstrapPlatformAdmin(
      "bootstrap@marketlocal.dev",
      "Bootstrap#2026",
    );
    await authService.ensureBootstrapPlatformAdmin(
      "bootstrap@marketlocal.dev",
      "Bootstrap#2026",
    );

    const app = createTestApp();
    const loginRes = await app.inject({
      method: "POST",
      url: "/auth/login",
      payload: {
        email: "bootstrap@marketlocal.dev",
        password: "Bootstrap#2026",
      },
    });
    expect(loginRes.statusCode).toBe(200);
    expect(loginRes.json<{ account: { role: string } }>().account.role).toBe(
      ADMIN_ROLES.ADMIN_PLATAFORMA,
    );
  });
});
