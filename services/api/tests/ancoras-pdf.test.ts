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

function docWithTwoAnchors(overrides?: {
  anc1Active?: boolean;
  anc1Codigo?: string;
  anc1TamanhoCm?: number;
  anc2TamanhoCm?: number;
  anc2Familia?: "tagStandard41h12" | "tag36h11";
}) {
  return {
    schema_version: 1,
    blocks: [
      {
        id: "wb-1",
        type: "walkable_boundary",
        x: 0,
        y: 0,
        width: 16,
        height: 12,
        label: "Salao",
      },
      {
        id: "open-1",
        type: "opening",
        x: 2,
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
        length: 8,
        depth: 1,
        rotation: 0,
        corredor: "C01",
        modulos: 4,
        lados: "ambos",
      },
      {
        id: "anc-1",
        type: "anchor",
        codigo: overrides?.anc1Codigo ?? "ANC-01",
        x: 2,
        y: 2,
        rotation: 0,
        ativa: overrides?.anc1Active ?? true,
        tamanho_cm: overrides?.anc1TamanhoCm ?? 12,
        familia: "tagStandard41h12",
        tag_id: 1,
      },
      {
        id: "anc-2",
        type: "anchor",
        codigo: "ANC-02",
        x: 12,
        y: 2,
        rotation: 0,
        ativa: true,
        tamanho_cm: overrides?.anc2TamanhoCm ?? 15,
        familia: overrides?.anc2Familia ?? "tag36h11",
        tag_id: 2,
      },
    ],
  };
}

describe("Ancoras: sugestoes, desativacao sem reuso e geracao de PDFs A4 em escala real", () => {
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
  let lojaA1Id = "";
  let lojaA2Id = "";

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
        payload: { nome: "Rede Norte", slug: "rede-norte" },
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
  });

  afterAll(async () => {
    await truncateAdminTables(db);
    await app.close();
    await db.close();
  });

  it("desativa Ancora, bloqueia reuso do codigo na mesma Loja, permite noutra Loja e preserva snapshot historico", async () => {
    const draft1 = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { rascunho: docWithTwoAnchors() },
    });
    expect(draft1.statusCode).toBe(200);

    const pub1 = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/publicar`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(pub1.statusCode).toBe(200);

    // Desativa ANC-01
    const deactivateRes = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/ancoras/anc-1/desativar`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(deactivateRes.statusCode).toBe(200);
    expect(deactivateRes.json().retired_anchor_codes).toContain("ANC-01");
    const deactivatedBlocks = deactivateRes.json().planta.rascunho.blocks as Array<{
      id: string;
      ativa?: boolean;
    }>;
    expect(deactivatedBlocks.find((b) => b.id === "anc-1")?.ativa).toBe(false);

    // Tenta reutilizar ANC-01 em novo bloco na mesma Loja -> 409
    const docReuse = docWithTwoAnchors({ anc1Active: false });
    docReuse.blocks.push({
      id: "anc-3",
      type: "anchor",
      codigo: "ANC-01",
      x: 8,
      y: 2,
      rotation: 0,
      ativa: true,
      tamanho_cm: 14,
      familia: "tagStandard41h12",
      tag_id: 9,
    });
    const reuseRes = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { rascunho: docReuse },
    });
    expect(reuseRes.statusCode).toBe(409);
    expect(reuseRes.json().code).toBe("ANCHOR_CODE_REUSE_FORBIDDEN");

    // Em outra Loja da mesma Rede, ANC-01 continua disponivel
    const otherLojaRes = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA2Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { rascunho: docWithTwoAnchors() },
    });
    expect(otherLojaRes.statusCode).toBe(200);

    // Rollback para v1 mantem snapshot historico imutavel, mas no rascunho restaurado ANC-01 segue inativa
    const rollbackRes = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/rollback/1`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(rollbackRes.statusCode).toBe(200);
    const restoredBlocks = rollbackRes.json().planta.rascunho.blocks as Array<{
      id: string;
      ativa?: boolean;
    }>;
    expect(restoredBlocks.find((b) => b.id === "anc-1")?.ativa).toBe(false);

    const histSnap = await db.query<{ snapshot: { blocks: Array<{ id: string; ativa?: boolean }> } }>(
      `SELECT pv.snapshot
       FROM planta_versoes pv
       INNER JOIN plantas p ON p.id = pv.planta_id
       WHERE p.loja_id = $1 AND pv.versao_planta = 1`,
      [lojaA1Id],
    );
    expect(
      histSnap.rows[0]?.snapshot.blocks.find((b) => b.id === "anc-1")?.ativa,
    ).toBe(true);
  });

  it("gera PDF A4 de Ancoras AprilTag 3 em escala fisica real e cartaz A4 de entrada da Loja com RBAC", async () => {
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { rascunho: docWithTwoAnchors({ anc1TamanhoCm: 12, anc2TamanhoCm: 15 }) },
    });

    const forbiddenAnchorsPdf = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta/ancoras/pdf`,
      headers: { authorization: `Bearer ${redeBToken}` },
    });
    expect(forbiddenAnchorsPdf.statusCode).toBe(403);

    const invalidQueryAnchorsPdf = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta/ancoras/pdf?anchor_ids=a&anchor_ids=b`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(invalidQueryAnchorsPdf.statusCode).toBe(400);

    const anchorsPdfRes = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta/ancoras/pdf`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(anchorsPdfRes.statusCode).toBe(200);
    expect(anchorsPdfRes.headers["content-type"]).toContain("application/pdf");

    const anchorsPdfText = anchorsPdfRes.rawPayload.toString("latin1");
    expect(anchorsPdfText.startsWith("%PDF-")).toBe(true);
    const decodedAnchorsText = [...anchorsPdfText.matchAll(/<([0-9a-fA-F]+)>/g)]
      .map((m) => Buffer.from(m[1] ?? "", "hex").toString("latin1"))
      .join("");
    expect(decodedAnchorsText).toContain("ANC-01");
    expect(decodedAnchorsText).toContain("ANC-02");
    expect(decodedAnchorsText).toContain("TOPO");
    expect(decodedAnchorsText).toContain("10,0 cm");
    expect(decodedAnchorsText).toContain("12,0 cm");
    expect(decodedAnchorsText).toContain("15,0 cm");

    // Verifica retangulos vetoriais em escala exata: 10,0 cm (283.46 pt), 12,0 cm (340.16 pt) e 15,0 cm (425.20 pt)
    const rectWidths = [
      ...anchorsPdfText.matchAll(/[\d.]+\s+[\d.]+\s+([\d.]+)\s+([\d.]+)\s+re/g),
    ].map((m) => Number.parseFloat(m[1] ?? "0"));
    expect(rectWidths.some((w) => Math.abs(w - (10 * 72) / 2.54) < 0.1)).toBe(true);
    expect(rectWidths.some((w) => Math.abs(w - (12 * 72) / 2.54) < 0.1)).toBe(true);
    expect(rectWidths.some((w) => Math.abs(w - (15 * 72) / 2.54) < 0.1)).toBe(true);

    // Cartaz A4 opcional de entrada com QR Code
    const posterRes = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/cartaz-entrada/pdf`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(posterRes.statusCode).toBe(200);
    expect(posterRes.headers["content-type"]).toContain("application/pdf");

    const posterText = posterRes.rawPayload.toString("latin1");
    expect(posterText.startsWith("%PDF-")).toBe(true);
    const decodedPosterText = [...posterText.matchAll(/<([0-9a-fA-F]+)>/g)]
      .map((m) => Buffer.from(m[1] ?? "", "hex").toString("latin1"))
      .join("");
    expect(decodedPosterText).toContain("REDE NORTE");
    expect(decodedPosterText).toContain("Norte Centro");
    expect(decodedPosterText).toContain("Comprador");
  });

  it("impede deactivateAnchor de gerar tag_id acima de 63 quando todos os IDs da familia estao ocupados", async () => {
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { rascunho: docWithTwoAnchors() },
    });

    await db.query(
      `UPDATE plantas
       SET rascunho = jsonb_set(
         rascunho,
         '{blocks}',
         (
           SELECT jsonb_agg(
             CASE WHEN elem->>'id' = 'anc-1' THEN elem - 'tag_id' ELSE elem END
           )
           FROM jsonb_array_elements(rascunho->'blocks') elem
         )
       )
       WHERE loja_id = $1`,
      [lojaA1Id],
    );
    await db.query(
      `DELETE FROM loja_ancora_codigos WHERE loja_id = $1 AND codigo = 'ANC-01'`,
      [lojaA1Id],
    );

    for (let id = 1; id <= 63; id++) {
      await db.query(
        `INSERT INTO loja_ancora_codigos (
           loja_id, anchor_block_id, codigo, tag_family, tag_id, ativa, desativada_em
         ) VALUES ($1, $2, $3, 'tagStandard41h12', $4, FALSE, now())
         ON CONFLICT DO NOTHING`,
        [lojaA1Id, `old-${id}`, `OLD-${id}`, id],
      );
    }

    const res = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/planta/ancoras/anc-1/desativar`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(res.statusCode).toBe(409);
    expect(res.json().code).toBe("ANCHOR_CODE_REUSE_FORBIDDEN");
  });
});
