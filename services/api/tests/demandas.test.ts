import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { AuthService } from "../src/auth/auth-service.js";
import { PostgresDatabase } from "../src/infra/database.js";
import { runMigrations } from "../src/infra/migrations.js";
import {
  createTestObjectStorage,
  TEST_DB_URL,
  TEST_JWT_CONFIG,
  truncateAdminTables,
} from "./helpers/test-context.js";

function samplePlanta() {
  return {
    schema_version: 1,
    blocks: [
      {
        id: "wb-1",
        type: "walkable_boundary",
        x: 0,
        y: 0,
        width: 14,
        height: 12,
        label: "Salao",
      },
      {
        id: "open-1",
        type: "opening",
        x: 4,
        y: 0,
        width: 3,
        rotation: 0,
        kind: "entrada_principal",
      },
      {
        id: "gond-1",
        type: "gondola_run",
        x: 3,
        y: 3,
        length: 4,
        depth: 1,
        rotation: 0,
        corredor: "C01",
        modulos: 2,
        lados: "ambos",
      },
      {
        id: "anc-1",
        type: "anchor",
        codigo: "ANC-01",
        x: 5.5,
        y: 1.5,
        rotation: 0,
        ativa: true,
        tamanho_cm: 14,
        familia: "tagStandard41h12",
        tag_id: 1,
      },
    ],
  };
}

describe("Fila outbox idempotente e painel Mais procurados sem localizacao", () => {
  const db = new PostgresDatabase(TEST_DB_URL);
  const storage = createTestObjectStorage();
  const app = buildApp({
    database: db,
    objectStorage: storage,
    jwt: TEST_JWT_CONFIG,
  });
  const authService = new AuthService(db, TEST_JWT_CONFIG);

  let platformToken = "";
  let redeAToken = "";
  let redeBToken = "";
  let operadorA1Token = "";
  let lojaA1Id = "";
  let lojaA2Id = "";
  let prodPapricaId = "";
  let prodIogurteId = "";
  let prodCafeId = "";
  let prodSulId = "";

  beforeAll(async () => {
    await runMigrations(db);
    await app.ready();
  });

  beforeEach(async () => {
    await truncateAdminTables(db);
    await authService.ensureBootstrapPlatformAdmin(
      "platform@marketlocal.dev",
      "Plataforma#2026",
    );
    platformToken = (
      await app.inject({
        method: "POST",
        url: "/auth/login",
        payload: {
          email: "platform@marketlocal.dev",
          password: "Plataforma#2026",
        },
      })
    ).json().access_token as string;

    const redeA = (
      await app.inject({
        method: "POST",
        url: "/redes",
        headers: { authorization: `Bearer ${platformToken}` },
        payload: { nome: "Rede Horizonte", slug: "rede-horizonte" },
      })
    ).json();
    const redeB = (
      await app.inject({
        method: "POST",
        url: "/redes",
        headers: { authorization: `Bearer ${platformToken}` },
        payload: { nome: "Rede Sul", slug: "rede-sul" },
      })
    ).json();

    await app.inject({
      method: "POST",
      url: `/redes/${redeA.id}/admins`,
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { email: "admin.a@marketlocal.dev", password: "Password#123" },
    });
    await app.inject({
      method: "POST",
      url: `/redes/${redeB.id}/admins`,
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { email: "admin.b@marketlocal.dev", password: "Password#123" },
    });

    redeAToken = (
      await app.inject({
        method: "POST",
        url: "/auth/login",
        payload: { email: "admin.a@marketlocal.dev", password: "Password#123" },
      })
    ).json().access_token as string;
    redeBToken = (
      await app.inject({
        method: "POST",
        url: "/auth/login",
        payload: { email: "admin.b@marketlocal.dev", password: "Password#123" },
      })
    ).json().access_token as string;

    lojaA1Id = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: { codigo: "LJ-A1", nome: "Horizonte Centro" },
      })
    ).json().id as string;
    lojaA2Id = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: { codigo: "LJ-A2", nome: "Horizonte Bairro" },
      })
    ).json().id as string;

    await app.inject({
      method: "POST",
      url: "/operadores",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        email: "op.a1@marketlocal.dev",
        password: "Password#123",
        loja_ids: [lojaA1Id],
      },
    });
    operadorA1Token = (
      await app.inject({
        method: "POST",
        url: "/auth/login",
        payload: { email: "op.a1@marketlocal.dev", password: "Password#123" },
      })
    ).json().access_token as string;

    for (const lojaId of [lojaA1Id, lojaA2Id]) {
      await app.inject({
        method: "PUT",
        url: `/lojas/${lojaId}/planta/rascunho`,
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: { rascunho: samplePlanta() },
      });
      await app.inject({
        method: "POST",
        url: `/lojas/${lojaId}/planta/publicar`,
        headers: { authorization: `Bearer ${redeAToken}` },
      });
    }

    prodPapricaId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo_interno: "COD-PAP",
          nome: "Páprica Defumada 50g",
          categoria: "Especiarias",
        },
      })
    ).json().id as string;

    prodIogurteId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo_interno: "COD-IOG",
          nome: "Iogurte Grego 400g",
          categoria: "Laticínios",
        },
      })
    ).json().id as string;

    prodCafeId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo_interno: "COD-CAF",
          nome: "Café Torrado 500g",
          categoria: "Mercearia",
        },
      })
    ).json().id as string;

    prodSulId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeBToken}` },
        payload: {
          codigo_interno: "SUL-01",
          nome: "Erva Mate Sul 1kg",
          categoria: "Bebidas",
        },
      })
    ).json().id as string;

    // Cafe ja tem Alocacao na Loja A1 (nao deve entrar em "sem localizacao")
    await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        produto_id: prodCafeId,
        posicao_id: "gond-1:esquerda:1",
        tipo: "principal",
      },
    });
  });

  afterAll(async () => {
    await truncateAdminTables(db);
    await app.close();
    await db.close();
  });

  it("ingere eventos outbox de forma idempotente, rejeita produto cross-Rede e ordena demandas sem localizacao", async () => {
    // Validacoes de entrada
    const badLoja = await app.inject({
      method: "POST",
      url: "/stores/invalid-uuid/events",
      payload: { events: [] },
    });
    expect(badLoja.statusCode).toBe(400);

    const badTipo = await app.inject({
      method: "POST",
      url: `/stores/${lojaA1Id}/events`,
      payload: {
        events: [
          {
            idempotency_key: "evt-invalid-tipo",
            tipo: "tipo_inexistente",
          },
        ],
      },
    });
    expect(badTipo.statusCode).toBe(400);

    // Envio em lote sem login (inclui eventos validos + 1 produto de outra Rede que deve ser rejeitado)
    const batchPayload = {
      events: [
        {
          idempotency_key: "evt-pap-1",
          tipo: "avisar_loja_mapear",
          produto_id: prodPapricaId,
          termo_busca: "paprica",
        },
        {
          idempotency_key: "evt-pap-2",
          tipo: "avisar_loja_mapear",
          produto_id: prodPapricaId,
        },
        {
          idempotency_key: "evt-pap-3",
          tipo: "busca_sem_alocacao",
          produto_id: prodPapricaId,
        },
        {
          idempotency_key: "evt-iog-1",
          tipo: "avisar_loja_mapear",
          produto_id: prodIogurteId,
        },
        {
          idempotency_key: "evt-nav-1",
          tipo: "navegacao_iniciada",
          produto_id: prodCafeId,
        },
        {
          idempotency_key: "evt-chegada-1",
          tipo: "chegada_confirmada",
          produto_id: prodCafeId,
        },
        {
          idempotency_key: "evt-cross-rede",
          tipo: "avisar_loja_mapear",
          produto_id: prodSulId,
        },
      ],
    };

    const firstPost = await app.inject({
      method: "POST",
      url: `/stores/${lojaA1Id}/events`,
      payload: batchPayload,
    });
    expect(firstPost.statusCode).toBe(200);
    expect(firstPost.json()).toMatchObject({
      accepted: 6,
      duplicates: 0,
      rejected: 1,
    });
    expect(firstPost.json().processed_keys).toHaveLength(6);
    expect(firstPost.json().processed_keys).not.toContain("evt-cross-rede");

    // Reenvio exatamente igual nao duplica no banco nem infla contagens
    const retryPost = await app.inject({
      method: "POST",
      url: `/stores/${lojaA1Id}/events`,
      payload: batchPayload,
    });
    expect(retryPost.statusCode).toBe(200);
    expect(retryPost.json()).toMatchObject({
      accepted: 0,
      duplicates: 6,
      rejected: 1,
    });

    // RBAC no painel administrativo de demandas
    const deniedPlatform = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/demandas/sem-localizacao`,
      headers: { authorization: `Bearer ${platformToken}` },
    });
    expect(deniedPlatform.statusCode).toBe(403);

    const deniedCrossRede = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/demandas/sem-localizacao`,
      headers: { authorization: `Bearer ${redeBToken}` },
    });
    expect(deniedCrossRede.statusCode).toBe(403);

    const deniedUnassignedOp = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA2Id}/demandas/sem-localizacao`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(deniedUnassignedOp.statusCode).toBe(403);

    // Painel retorna Paprica (2 avisar + 1 busca = 3) antes de Iogurte (1), e omite Cafe (ja alocado) e Sul
    const demandasRes = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/demandas/sem-localizacao`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(demandasRes.statusCode).toBe(200);
    const demandas = demandasRes.json().demandas as Array<{
      produto_id: string;
      codigo_interno: string;
      nome: string;
      avisar_loja_count: number;
      busca_sem_alocacao_count: number;
      total_demandas: number;
    }>;

    expect(demandas.map((d) => d.produto_id)).toEqual([
      prodPapricaId,
      prodIogurteId,
    ]);
    expect(demandas[0]).toMatchObject({
      codigo_interno: "COD-PAP",
      avisar_loja_count: 2,
      busca_sem_alocacao_count: 1,
      total_demandas: 3,
    });
    expect(demandas[1]).toMatchObject({
      codigo_interno: "COD-IOG",
      avisar_loja_count: 1,
      busca_sem_alocacao_count: 0,
      total_demandas: 1,
    });

    // Loja A2 nao recebeu demandas da Loja A1
    const demandasA2 = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA2Id}/demandas/sem-localizacao`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(demandasA2.statusCode).toBe(200);
    expect(demandasA2.json().demandas).toEqual([]);

    // Ao alocar Paprica na Loja A1, ela sai da lista "sem localizacao"
    await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: {
        produto_id: prodPapricaId,
        posicao_id: "gond-1:direita:1",
        tipo: "principal",
      },
    });
    const afterMapped = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/demandas/sem-localizacao`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(
      (afterMapped.json().demandas as Array<{ produto_id: string }>).map(
        (d) => d.produto_id,
      ),
    ).toEqual([prodIogurteId]);
  });
});
