import { afterAll, afterEach, beforeAll, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app.js";
import { hashPassword } from "../src/auth/password.js";
import { ADMIN_ROLES } from "../src/domain/roles.js";
import { PostgresDatabase } from "../src/infra/database.js";
import { runMigrations } from "../src/infra/migrations.js";
import type { StructuredLogEntry } from "../src/observability/logger.js";
import {
  createTestObjectStorage,
  TEST_DB_URL,
  TEST_JWT_CONFIG,
  truncateAdminTables,
} from "./helpers/test-context.js";

describe("Provisionamento multi-Rede, Lojas e RBAC", () => {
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

  async function loginAs(
    app: FastifyInstance,
    email: string,
    password: string,
  ): Promise<string> {
    const res = await app.inject({
      method: "POST",
      url: "/auth/login",
      payload: { email, password },
    });
    expect(res.statusCode).toBe(200);
    return res.json<{ access_token: string }>().access_token;
  }

  it("isola Redes, Lojas e Operadores entre os 3 papeis RBAC, permite listar/reatribuir Operadores e registra logs", async () => {
    const hash = await hashPassword("SenhaSegura#2026");
    await database.query(
      `INSERT INTO admin_accounts (email, password_hash, role, rede_id)
       VALUES ($1, $2, $3, NULL)`,
      ["plataforma@marketlocal.dev", hash, ADMIN_ROLES.ADMIN_PLATAFORMA],
    );

    const logs: StructuredLogEntry[] = [];
    const app = buildApp({
      database,
      objectStorage: createTestObjectStorage(),
      jwt: TEST_JWT_CONFIG,
      logSink: (entry) => logs.push(entry),
    });
    apps.push(app);

    const platformToken = await loginAs(
      app,
      "plataforma@marketlocal.dev",
      "SenhaSegura#2026",
    );

    const redeARes = await app.inject({
      method: "POST",
      url: "/redes",
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { nome: "Rede Horizonte", slug: "rede-horizonte" },
    });
    expect(redeARes.statusCode).toBe(201);
    const redeA = redeARes.json<{ id: string; nome: string; slug: string }>();

    const redeBRes = await app.inject({
      method: "POST",
      url: "/redes",
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { nome: "Mercantil Sul", slug: "mercantil-sul" },
    });
    expect(redeBRes.statusCode).toBe(201);
    const redeB = redeBRes.json<{ id: string }>();

    const listRedesRes = await app.inject({
      method: "GET",
      url: "/redes",
      headers: { authorization: `Bearer ${platformToken}` },
    });
    expect(listRedesRes.statusCode).toBe(200);
    expect(listRedesRes.json<Array<{ id: string }>>().map((r) => r.id)).toEqual([
      redeA.id,
      redeB.id,
    ]);

    const adminARes = await app.inject({
      method: "POST",
      url: `/redes/${redeA.id}/admins`,
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { email: "admin@horizonte.dev", password: "SenhaRedeA#2026" },
    });
    expect(adminARes.statusCode).toBe(201);

    const adminBRes = await app.inject({
      method: "POST",
      url: `/redes/${redeB.id}/admins`,
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { email: "admin@sul.dev", password: "SenhaRedeB#2026" },
    });
    expect(adminBRes.statusCode).toBe(201);

    const platformLojasRes = await app.inject({
      method: "GET",
      url: "/lojas",
      headers: { authorization: `Bearer ${platformToken}` },
    });
    expect(platformLojasRes.statusCode).toBe(403);

    const adminAToken = await loginAs(
      app,
      "admin@horizonte.dev",
      "SenhaRedeA#2026",
    );
    const adminBToken = await loginAs(app, "admin@sul.dev", "SenhaRedeB#2026");

    const lojaA1Res = await app.inject({
      method: "POST",
      url: "/lojas",
      headers: { authorization: `Bearer ${adminAToken}` },
      payload: {
        codigo: "LJ-001",
        nome: "Loja Centro",
        latitude: -23.55052,
        longitude: -46.63331,
      },
    });
    expect(lojaA1Res.statusCode).toBe(201);
    const lojaA1 = lojaA1Res.json<{
      id: string;
      rede_id: string;
      latitude: number | null;
      longitude: number | null;
    }>();
    expect(lojaA1.rede_id).toBe(redeA.id);
    expect(lojaA1.latitude).toBeCloseTo(-23.55052, 5);
    expect(lojaA1.longitude).toBeCloseTo(-46.63331, 5);

    const lojaA2Res = await app.inject({
      method: "POST",
      url: "/lojas",
      headers: { authorization: `Bearer ${adminAToken}` },
      payload: { codigo: "LJ-002", nome: "Loja Paulista" },
    });
    expect(lojaA2Res.statusCode).toBe(201);
    const lojaA2 = lojaA2Res.json<{ id: string; latitude: number | null }>();
    expect(lojaA2.latitude).toBeNull();

    const lojaB1Res = await app.inject({
      method: "POST",
      url: "/lojas",
      headers: { authorization: `Bearer ${adminBToken}` },
      payload: { codigo: "SUL-01", nome: "Loja Pinheiros" },
    });
    expect(lojaB1Res.statusCode).toBe(201);
    const lojaB1 = lojaB1Res.json<{ id: string }>();

    const listA = await app.inject({
      method: "GET",
      url: "/lojas",
      headers: { authorization: `Bearer ${adminAToken}` },
    });
    expect(listA.statusCode).toBe(200);
    expect(listA.json<Array<{ id: string }>>().map((l) => l.id)).toEqual([
      lojaA1.id,
      lojaA2.id,
    ]);

    expect(
      (
        await app.inject({
          method: "GET",
          url: `/lojas/${lojaB1.id}`,
          headers: { authorization: `Bearer ${adminAToken}` },
        })
      ).statusCode,
    ).toBe(403);

    expect(
      (
        await app.inject({
          method: "POST",
          url: "/redes",
          headers: { authorization: `Bearer ${adminAToken}` },
          payload: { nome: "Invasora", slug: "invasora" },
        })
      ).statusCode,
    ).toBe(403);

    const crossRedeOperador = await app.inject({
      method: "POST",
      url: "/operadores",
      headers: { authorization: `Bearer ${adminAToken}` },
      payload: {
        email: "op-invalido@horizonte.dev",
        password: "SenhaOp#2026",
        loja_ids: [lojaB1.id],
      },
    });
    expect(crossRedeOperador.statusCode).toBe(403);

    const createOpRes = await app.inject({
      method: "POST",
      url: "/operadores",
      headers: { authorization: `Bearer ${adminAToken}` },
      payload: {
        email: "op1@horizonte.dev",
        password: "SenhaOp#2026",
        loja_ids: [lojaA1.id],
      },
    });
    expect(createOpRes.statusCode).toBe(201);
    const opCreated = createOpRes.json<{
      id: string;
      rede_id: string;
      loja_ids: string[];
    }>();
    expect(opCreated).toMatchObject({
      rede_id: redeA.id,
      loja_ids: [lojaA1.id],
    });

    const listOpsRes = await app.inject({
      method: "GET",
      url: "/operadores",
      headers: { authorization: `Bearer ${adminAToken}` },
    });
    expect(listOpsRes.statusCode).toBe(200);
    expect(listOpsRes.json<Array<{ id: string }>>().map((o) => o.id)).toEqual([
      opCreated.id,
    ]);

    const listOpsB = await app.inject({
      method: "GET",
      url: "/operadores",
      headers: { authorization: `Bearer ${adminBToken}` },
    });
    expect(listOpsB.statusCode).toBe(200);
    expect(listOpsB.json()).toEqual([]);

    const opToken = await loginAs(app, "op1@horizonte.dev", "SenhaOp#2026");

    const opListLojas = await app.inject({
      method: "GET",
      url: "/lojas",
      headers: { authorization: `Bearer ${opToken}` },
    });
    expect(opListLojas.statusCode).toBe(200);
    expect(opListLojas.json<Array<{ id: string }>>().map((l) => l.id)).toEqual([
      lojaA1.id,
    ]);

    expect(
      (
        await app.inject({
          method: "GET",
          url: `/lojas/${lojaA1.id}`,
          headers: { authorization: `Bearer ${opToken}` },
        })
      ).statusCode,
    ).toBe(200);

    expect(
      (
        await app.inject({
          method: "GET",
          url: `/lojas/${lojaA2.id}`,
          headers: { authorization: `Bearer ${opToken}` },
        })
      ).statusCode,
    ).toBe(403);

    expect(
      (
        await app.inject({
          method: "GET",
          url: `/lojas/${lojaB1.id}`,
          headers: { authorization: `Bearer ${opToken}` },
        })
      ).statusCode,
    ).toBe(403);

    expect(
      (
        await app.inject({
          method: "POST",
          url: "/lojas",
          headers: { authorization: `Bearer ${opToken}` },
          payload: { codigo: "LJ-999", nome: "Nao Permitida" },
        })
      ).statusCode,
    ).toBe(403);

    expect(
      (
        await app.inject({
          method: "PUT",
          url: `/operadores/${opCreated.id}/lojas`,
          headers: { authorization: `Bearer ${adminBToken}` },
          payload: { loja_ids: [lojaB1.id] },
        })
      ).statusCode,
    ).toBe(403);

    const reassignRes = await app.inject({
      method: "PUT",
      url: `/operadores/${opCreated.id}/lojas`,
      headers: { authorization: `Bearer ${adminAToken}` },
      payload: { loja_ids: [lojaA1.id, lojaA2.id] },
    });
    expect(reassignRes.statusCode).toBe(200);
    expect(reassignRes.json<{ loja_ids: string[] }>().loja_ids.sort()).toEqual(
      [lojaA1.id, lojaA2.id].sort(),
    );

    const opMeAfterReassign = await app.inject({
      method: "GET",
      url: "/auth/me",
      headers: { authorization: `Bearer ${opToken}` },
    });
    expect(opMeAfterReassign.statusCode).toBe(200);
    expect(
      opMeAfterReassign.json<{ loja_ids: string[] }>().loja_ids.sort(),
    ).toEqual([lojaA1.id, lojaA2.id].sort());

    const opListAfterReassign = await app.inject({
      method: "GET",
      url: "/lojas",
      headers: { authorization: `Bearer ${opToken}` },
    });
    expect(
      opListAfterReassign.json<Array<{ id: string }>>().map((l) => l.id),
    ).toEqual([lojaA1.id, lojaA2.id]);

    const deniedMatrix: Array<{
      role: string;
      token: string;
      method: "GET" | "POST" | "PUT";
      url: string;
      payload?: Record<string, unknown>;
    }> = [
      {
        role: "AdminPlataforma",
        token: platformToken,
        method: "POST",
        url: "/lojas",
        payload: { codigo: "LJ-X", nome: "Bloqueada" },
      },
      {
        role: "AdminPlataforma",
        token: platformToken,
        method: "GET",
        url: `/lojas/${lojaA1.id}`,
      },
      {
        role: "AdminPlataforma",
        token: platformToken,
        method: "GET",
        url: "/operadores",
      },
      {
        role: "AdminPlataforma",
        token: platformToken,
        method: "POST",
        url: "/operadores",
        payload: {
          email: "op-plat@marketlocal.dev",
          password: "SenhaOp#2026",
          loja_ids: [lojaA1.id],
        },
      },
      {
        role: "AdminPlataforma",
        token: platformToken,
        method: "PUT",
        url: `/operadores/${opCreated.id}/lojas`,
        payload: { loja_ids: [lojaA1.id] },
      },
      {
        role: "AdminRede",
        token: adminAToken,
        method: "GET",
        url: "/redes",
      },
      {
        role: "AdminRede",
        token: adminAToken,
        method: "POST",
        url: `/redes/${redeA.id}/admins`,
        payload: { email: "extra@horizonte.dev", password: "SenhaRedeA#2026" },
      },
      {
        role: "OperadorLoja",
        token: opToken,
        method: "GET",
        url: "/redes",
      },
      {
        role: "OperadorLoja",
        token: opToken,
        method: "POST",
        url: "/redes",
        payload: { nome: "Invasora Op", slug: "invasora-op" },
      },
      {
        role: "OperadorLoja",
        token: opToken,
        method: "POST",
        url: `/redes/${redeA.id}/admins`,
        payload: { email: "op-admin@horizonte.dev", password: "SenhaOp#2026" },
      },
      {
        role: "OperadorLoja",
        token: opToken,
        method: "GET",
        url: "/operadores",
      },
      {
        role: "OperadorLoja",
        token: opToken,
        method: "POST",
        url: "/operadores",
        payload: {
          email: "op2@horizonte.dev",
          password: "SenhaOp#2026",
          loja_ids: [lojaA1.id],
        },
      },
      {
        role: "OperadorLoja",
        token: opToken,
        method: "PUT",
        url: `/operadores/${opCreated.id}/lojas`,
        payload: { loja_ids: [lojaA1.id] },
      },
    ];

    for (const check of deniedMatrix) {
      const res = await app.inject({
        method: check.method,
        url: check.url,
        headers: { authorization: `Bearer ${check.token}` },
        ...(check.payload ? { payload: check.payload } : {}),
      });
      expect(
        res.statusCode,
        `${check.role} ${check.method} ${check.url} deve retornar 403`,
      ).toBe(403);
    }

    const lojaLog = logs.find(
      (entry) =>
        entry.url === `/lojas/${lojaA1.id}` && entry.status_code === 200,
    );
    expect(lojaLog).toBeDefined();
    expect(lojaLog?.rede_id).toBe(redeA.id);
    expect(lojaLog?.loja_id).toBe(lojaA1.id);
  });
});
