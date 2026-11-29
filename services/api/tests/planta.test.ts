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

function validPlantaPayload(overrides?: {
  corridorY?: number;
  withAnchor?: boolean;
  unreachableGondola?: boolean;
  longHallWidth?: number;
  removedPosicaoIds?: string[];
  georreferenciamento?: {
    latitude: number;
    longitude: number;
    azimute: number;
  };
}) {
  const width = overrides?.longHallWidth ?? 14;
  const blocks: Array<Record<string, unknown>> = [
    {
      id: "wb-1",
      type: "walkable_boundary",
      x: 0,
      y: 0,
      width,
      height: 12,
      label: "Salao Principal",
    },
    {
      id: "open-main",
      type: "opening",
      x: 1,
      y: 0,
      width: 2.5,
      rotation: 0,
      kind: "entrada_principal",
      label: "Entrada Principal",
    },
    {
      id: "sec-1",
      type: "section",
      x: 2,
      y: 2,
      width: 6,
      height: 5,
      nome: "Mercearia",
    },
    {
      id: "gond-1",
      type: "gondola_run",
      x: 2,
      y: 3,
      length: 5,
      depth: 1,
      rotation: 0,
      corredor: "C01",
      modulos: 3,
      lados: "ambos",
      secao_id: "sec-1",
      ...(overrides?.removedPosicaoIds
        ? { removed_posicao_ids: overrides.removedPosicaoIds }
        : {}),
    },
  ];

  if (overrides?.corridorY !== undefined) {
    blocks.push({
      id: "gond-2",
      type: "gondola_run",
      x: 2,
      y: overrides.corridorY,
      length: 5,
      depth: 1,
      rotation: 0,
      corredor: "C02",
      modulos: 2,
      lados: "ambos",
    });
  }

  if (overrides?.withAnchor ?? true) {
    blocks.push({
      id: "anc-1",
      type: "anchor",
      codigo: "ANC-01",
      x: 1.5,
      y: 1.5,
      rotation: 0,
      ativa: true,
    });
  }

  if (overrides?.unreachableGondola) {
    blocks.push(
      {
        id: "wall-1",
        type: "fixture_block",
        x: 8,
        y: 2,
        width: 4,
        height: 0.25,
        rotation: 0,
        kind: "parede_interna",
      },
      {
        id: "wall-2",
        type: "fixture_block",
        x: 8,
        y: 9.75,
        width: 4,
        height: 0.25,
        rotation: 0,
        kind: "parede_interna",
      },
      {
        id: "wall-3",
        type: "fixture_block",
        x: 8,
        y: 2.25,
        width: 0.25,
        height: 7.5,
        rotation: 0,
        kind: "parede_interna",
      },
      {
        id: "wall-4",
        type: "fixture_block",
        x: 11.75,
        y: 2.25,
        width: 0.25,
        height: 7.5,
        rotation: 0,
        kind: "parede_interna",
      },
      {
        id: "gond-trapped",
        type: "gondola_run",
        x: 9.5,
        y: 5.5,
        length: 1.5,
        depth: 1,
        rotation: 0,
        corredor: "C99",
        modulos: 1,
        lados: "esquerda",
      },
    );
  }

  return {
    schema_version: 1,
    blocks,
    ...(overrides?.georreferenciamento
      ? { georreferenciamento: overrides.georreferenciamento }
      : {}),
  };
}

describe("Planta 2D API, validacao server-side, impacto de Posicao e rollback (PostgreSQL + MinIO)", () => {
  const db = new PostgresDatabase(TEST_DB_URL);
  const storage = createTestObjectStorage();
  const app = buildApp({
    database: db,
    objectStorage: storage,
    jwt: TEST_JWT_CONFIG,
  });
  const authService = new AuthService(db, TEST_JWT_CONFIG);

  let platformToken = "";
  let redeAId = "";
  let redeAToken = "";
  let redeBToken = "";
  let operadorAToken = "";
  let lojaA1Id = "";
  let lojaA2Id = "";
  let lojaB1Id = "";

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

    const pLogin = await app.inject({
      method: "POST",
      url: "/auth/login",
      payload: {
        email: "platform@marketlocal.dev",
        password: "Plataforma#2026",
      },
    });
    platformToken = pLogin.json().access_token as string;

    const redeA = (
      await app.inject({
        method: "POST",
        url: "/redes",
        headers: { authorization: `Bearer ${platformToken}` },
        payload: { nome: "Rede Norte", slug: "rede-norte" },
      })
    ).json();
    redeAId = redeA.id as string;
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
      payload: { email: "admin.norte@marketlocal.dev", password: "Password#123" },
    });
    await app.inject({
      method: "POST",
      url: `/redes/${redeB.id}/admins`,
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { email: "admin.sul@marketlocal.dev", password: "Password#123" },
    });

    redeAToken = (
      await app.inject({
        method: "POST",
        url: "/auth/login",
        payload: { email: "admin.norte@marketlocal.dev", password: "Password#123" },
      })
    ).json().access_token as string;
    redeBToken = (
      await app.inject({
        method: "POST",
        url: "/auth/login",
        payload: { email: "admin.sul@marketlocal.dev", password: "Password#123" },
      })
    ).json().access_token as string;

    lojaA1Id = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: { codigo: "LJ-A1", nome: "Norte Centro" },
      })
    ).json().id as string;

    lojaA2Id = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: { codigo: "LJ-A2", nome: "Norte Bairro" },
      })
    ).json().id as string;

    lojaB1Id = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeBToken}` },
        payload: { codigo: "LJ-B1", nome: "Sul Centro" },
      })
    ).json().id as string;

    await app.inject({
      method: "POST",
      url: "/operadores",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        email: "op.norte@marketlocal.dev",
        password: "Password#123",
        loja_ids: [lojaA1Id],
      },
    });

    operadorAToken = (
      await app.inject({
        method: "POST",
        url: "/auth/login",
        payload: { email: "op.norte@marketlocal.dev", password: "Password#123" },
      })
    ).json().access_token as string;
  });

  afterAll(async () => {
    await truncateAdminTables(db);
    await app.close();
    await db.close();
  });

  it("aplica RBAC multi-Rede e vinculo Operador 1..N Loja nos endpoints de Planta", async () => {
    const crossRede = await app.inject({
      method: "GET",
      url: `/lojas/${lojaB1Id}/planta`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(crossRede.statusCode).toBe(403);

    const unassignedOp = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA2Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: { rascunho: validPlantaPayload() },
    });
    expect(unassignedOp.statusCode).toBe(403);

    const platformDenied = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta`,
      headers: { authorization: `Bearer ${platformToken}` },
    });
    expect(platformDenied.statusCode).toBe(403);

    const allowedOp = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(allowedOp.statusCode).toBe(200);
    expect(allowedOp.json().planta).toBeNull();
  });

  it("suporta Loja 1:N Planta (andar e ordem) com unicidade de 1 Planta ativa e georreferenciamento afim", async () => {
    const saveRes = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        nome: "Terreo",
        andar: 0,
        rascunho: validPlantaPayload({
          georreferenciamento: {
            latitude: -1.4558,
            longitude: -48.5039,
            azimute: 45,
          },
        }),
      },
    });
    expect(saveRes.statusCode).toBe(200);
    expect(saveRes.json().planta.andar).toBe(0);
    expect(saveRes.json().planta.ordem).toBe(0);
    expect(saveRes.json().planta.georreferenciamento).toEqual({
      latitude: -1.4558,
      longitude: -48.5039,
      azimute: 45,
    });

    // Segunda Planta inativa na mesma Loja (1:N com andar e ordem diferentes)
    await db.query(
      `INSERT INTO plantas (loja_id, nome, andar, ordem, ativa, versao_planta, rascunho)
       VALUES ($1, 'Mezanino', 1, 1, FALSE, 0, $2::jsonb)`,
      [lojaA1Id, JSON.stringify(validPlantaPayload())],
    );

    const countRes = await db.query<{ total: string }>(
      "SELECT COUNT(*)::text AS total FROM plantas WHERE loja_id = $1",
      [lojaA1Id],
    );
    expect(countRes.rows[0]?.total).toBe("2");

    // Unicidade parcial: segunda Planta ativa na mesma Loja falha
    await expect(
      db.query(
        `INSERT INTO plantas (loja_id, nome, andar, ordem, ativa, versao_planta, rascunho)
         VALUES ($1, 'Duplicada', 2, 2, TRUE, 0, $2::jsonb)`,
        [lojaA1Id, JSON.stringify(validPlantaPayload())],
      ),
    ).rejects.toThrow();
  });

  it("envia referencia de fundo ao MinIO restrita ao editor e nunca a inclui no snapshot publicado", async () => {
    const pngBase64 = Buffer.from("fake-png-bytes-planta-referencia").toString(
      "base64",
    );
    const uploadRes = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/referencia-fundo`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        file_name: "loja-centro.png",
        content_type: "image/png",
        content_base64: pngBase64,
      },
    });
    expect(uploadRes.statusCode).toBe(201);
    const uploaded = uploadRes.json();
    expect(uploaded.storage_key).toContain(lojaA1Id);

    const draftRes = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        rascunho: validPlantaPayload(),
        referencia_fundo: {
          storage_key: uploaded.storage_key,
          file_name: uploaded.file_name,
          content_type: uploaded.content_type,
          opacity: 0.5,
          ponto_a_px: { x: 0, y: 0 },
          ponto_b_px: { x: 400, y: 0 },
          distancia_metros: 10,
          metros_por_pixel: 0.025,
        },
      },
    });
    expect(draftRes.statusCode).toBe(200);
    expect(draftRes.json().planta.referencia_fundo.storage_key).toBe(
      uploaded.storage_key,
    );

    const downloadRef = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta/referencia-fundo`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(downloadRef.statusCode).toBe(200);
    expect(downloadRef.rawPayload.toString()).toBe(
      "fake-png-bytes-planta-referencia",
    );

    const pubRes = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/publicar`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(pubRes.statusCode).toBe(200);
    expect(pubRes.json().versao_publicada).toBe(1);

    const versionRow = await db.query<{ snapshot: Record<string, unknown> }>(
      `SELECT pv.snapshot
       FROM planta_versoes pv
       INNER JOIN plantas p ON p.id = pv.planta_id
       WHERE p.loja_id = $1 AND pv.versao_planta = 1`,
      [lojaA1Id],
    );
    const snapshot = versionRow.rows[0]?.snapshot;
    expect(snapshot).toBeDefined();
    expect("referencia_fundo" in (snapshot ?? {})).toBe(false);
  });

  it("bloqueia publicacao com erros topologicos (422) e permite com alertas ambar", async () => {
    // 1. Sem Ancora ativa -> 422
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: { rascunho: validPlantaPayload({ withAnchor: false }) },
    });

    const blockedNoAnchor = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/publicar`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(blockedNoAnchor.statusCode).toBe(422);
    expect(blockedNoAnchor.json().validation.can_publish).toBe(false);

    // 2. Corredor < 0,90 m e Posicao inacessivel -> 422
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        rascunho: validPlantaPayload({
          corridorY: 4.5, // gap 0,50 m
          unreachableGondola: true,
        }),
      },
    });
    const blockedTopo = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/publicar`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(blockedTopo.statusCode).toBe(422);
    const codes = (
      blockedTopo.json().validation.errors as Array<{ code: string }>
    ).map((e) => e.code);
    expect(codes).toContain("narrowCorridorBlocking");
    expect(codes).toContain("unreachablePosicao");

    // 3. Corredor entre 0,90 m e 1,40 m + trecho > 15 m sem Ancora -> publica com warnings
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        rascunho: validPlantaPayload({
          corridorY: 5.25, // gap = 5.25 - 4.0 = 1.25 m
          longHallWidth: 20,
        }),
      },
    });
    const okWithWarnings = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/publicar`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(okWithWarnings.statusCode).toBe(200);
    expect(okWithWarnings.json().versao_publicada).toBe(1);
    const warnCodes = (
      okWithWarnings.json().validation.warnings as Array<{ code: string }>
    ).map((w) => w.code);
    expect(warnCodes).toContain("narrowCorridorWarning");
    expect(warnCodes).toContain("longStretchWithoutAnchor");
  });

  it("exibe contagem de Produtos impactados ao remover Posicao e preserva Produtos sem Alocacao apos confirmar", async () => {
    const saveInitial = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: { rascunho: validPlantaPayload() },
    });
    expect(saveInitial.statusCode).toBe(200);
    const plantaId = saveInitial.json().planta.id as string;

    const targetPosicaoId = "gond-1:esquerda:1";
    const prod1 = (
      await db.query<{ id: string }>(
        `INSERT INTO produtos (rede_id, codigo_interno, nome, disponivel)
         VALUES ($1, 'PROD-1', 'Cafe Torrado', TRUE) RETURNING id`,
        [redeAId],
      )
    ).rows[0];
    const prod2 = (
      await db.query<{ id: string }>(
        `INSERT INTO produtos (rede_id, codigo_interno, nome, disponivel)
         VALUES ($1, 'PROD-2', 'Acucar Cristal', TRUE) RETURNING id`,
        [redeAId],
      )
    ).rows[0];
    if (!prod1 || !prod2) {
      throw new Error("Falha ao inserir Produtos de teste");
    }

    await db.query(
      `INSERT INTO alocacoes (planta_id, posicao_id, produto_id, tipo)
       VALUES ($1, $2, $3, 'principal'), ($1, $2, $4, 'secundaria')`,
      [plantaId, targetPosicaoId, prod1.id, prod2.id],
    );

    const impactRes = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/posicoes/impacto`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: { posicao_ids: [targetPosicaoId] },
    });
    expect(impactRes.statusCode).toBe(200);
    expect(impactRes.json().impacted_produtos_count).toBe(2);

    // Salvar sem confirmar retorna 409 com contagem exata
    const unconfirmed = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        rascunho: validPlantaPayload({ removedPosicaoIds: [targetPosicaoId] }),
      },
    });
    expect(unconfirmed.statusCode).toBe(409);
    expect(unconfirmed.json().impacted_produtos_count).toBe(2);

    // Salvar confirmando remove Alocacoes e preserva Produtos como disponiveis
    const confirmed = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        rascunho: validPlantaPayload({ removedPosicaoIds: [targetPosicaoId] }),
        confirmar_remocao_posicoes: true,
      },
    });
    expect(confirmed.statusCode).toBe(200);
    expect(confirmed.json().removed_alocacoes_produtos_count).toBe(2);

    const remainingAlocs = await db.query<{ total: string }>(
      "SELECT COUNT(*)::text AS total FROM alocacoes WHERE planta_id = $1",
      [plantaId],
    );
    expect(remainingAlocs.rows[0]?.total).toBe("0");

    const remainingProds = await db.query<{ id: string; disponivel: boolean }>(
      "SELECT id, disponivel FROM produtos WHERE rede_id = $1 ORDER BY codigo_interno",
      [redeAId],
    );
    expect(remainingProds.rows).toHaveLength(2);
    expect(remainingProds.rows.every((p) => p.disponivel)).toBe(true);
  });

  it("publica versoes incrementais mantendo ultimas 5 e realiza rollback em um clique", async () => {
    for (let v = 1; v <= 6; v++) {
      await app.inject({
        method: "PUT",
        url: `/lojas/${lojaA1Id}/planta/rascunho`,
        headers: { authorization: `Bearer ${operadorAToken}` },
        payload: {
          rascunho: validPlantaPayload({
            georreferenciamento: {
              latitude: -1.45,
              longitude: -48.5,
              azimute: v * 10,
            },
          }),
        },
      });
      const pub = await app.inject({
        method: "POST",
        url: `/lojas/${lojaA1Id}/planta/publicar`,
        headers: { authorization: `Bearer ${operadorAToken}` },
      });
      expect(pub.statusCode).toBe(200);
      expect(pub.json().versao_publicada).toBe(v);
    }

    const versionsRes = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta/versoes`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(versionsRes.statusCode).toBe(200);
    const versoes = versionsRes.json().versoes as Array<{
      versao_planta: number;
    }>;
    expect(versoes.map((x) => x.versao_planta)).toEqual([6, 5, 4, 3, 2]);

    // Rollback para a versao 2 -> vira versao_planta = 7 com dados da versao 2
    const rollbackRes = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/rollback/2`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(rollbackRes.statusCode).toBe(200);
    expect(rollbackRes.json().planta.versao_planta).toBe(7);
    expect(rollbackRes.json().planta.georreferenciamento.azimute).toBe(20);
    expect(
      (rollbackRes.json().versoes as Array<{ versao_planta: number }>).map(
        (x) => x.versao_planta,
      ),
    ).toEqual([7, 6, 5, 4, 3]);

    // Versao 1 foi podada (fora das 5 ultimas) -> 404
    const prunedRollback = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/rollback/1`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(prunedRollback.statusCode).toBe(404);

    // Parametro :versao nao-canonico rejeitado por Valibot (400)
    const malformedVersion = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/rollback/1.0`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(malformedVersion.statusCode).toBe(400);
  });

  it("rejeita storage_key de outra Loja/Rede (IDOR), trata 404/403 em referencia-fundo e evita colisao de ordem", async () => {
    // 1. Sem referencia configurada -> 404
    const missingRef = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta/referencia-fundo`,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(missingRef.statusCode).toBe(404);

    // 2. Upload legitimo na Loja B -> Operador da Rede A tenta anexar storage_key da Loja B no rascunho da Loja A1
    const uploadB = await app.inject({
      method: "POST",
      url: `/lojas/${lojaB1Id}/planta/referencia-fundo`,
      headers: { authorization: `Bearer ${redeBToken}` },
      payload: {
        file_name: "segredo-b.png",
        content_type: "image/png",
        content_base64: Buffer.from("secret-rede-b").toString("base64"),
      },
    });
    expect(uploadB.statusCode).toBe(201);
    const foreignKey = uploadB.json().storage_key as string;

    const idorSave = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        rascunho: validPlantaPayload(),
        referencia_fundo: {
          storage_key: foreignKey,
          file_name: "roubada.png",
          content_type: "image/png",
          opacity: 0.5,
          ponto_a_px: { x: 0, y: 0 },
          ponto_b_px: { x: 100, y: 0 },
          distancia_metros: 5,
          metros_por_pixel: 0.05,
        },
      },
    });
    expect(idorSave.statusCode).toBe(403);

    // 3. Admin da Rede B nao pode baixar referencia de Loja da Rede A
    const crossDownload = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta/referencia-fundo`,
      headers: { authorization: `Bearer ${redeBToken}` },
    });
    expect(crossDownload.statusCode).toBe(403);

    // 4. Planta inativa ja ocupa ordem = 0 -> salvar nova Planta ativa calcula proximo ordem sem colisao
    await db.query(
      `INSERT INTO plantas (loja_id, nome, andar, ordem, ativa, versao_planta, rascunho)
       VALUES ($1, 'Historica Inativa', 0, 0, FALSE, 0, $2::jsonb)`,
      [lojaA1Id, JSON.stringify(validPlantaPayload())],
    );
    const nextOrderSave = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: { nome: "Nova Ativa", rascunho: validPlantaPayload() },
    });
    expect(nextOrderSave.statusCode).toBe(200);
    expect(nextOrderSave.json().planta.ordem).toBe(1);
  });
});
