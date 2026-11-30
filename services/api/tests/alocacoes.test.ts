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

function samplePlantaWithGondola(corredor = "C01") {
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
        label: "Salao Principal",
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
        length: 6,
        depth: 1,
        rotation: 0,
        corredor,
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

describe("Alocacoes por Loja, versao_catalogo independente e CSV da Loja", () => {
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
  let operadorA1Token = "";
  let redeBToken = "";
  let lojaA1Id = "";
  let lojaA2Id = "";
  let lojaB1Id = "";
  let produtoCafeId = "";
  let produtoArrozId = "";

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
    lojaB1Id = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeBToken}` },
        payload: { codigo: "LJ-B1", nome: "Sul Matriz" },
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

    // Salva e publica Plantas em LJ-A1 e LJ-A2 (versao_planta = 1)
    for (const lojaId of [lojaA1Id, lojaA2Id]) {
      await app.inject({
        method: "PUT",
        url: `/lojas/${lojaId}/planta/rascunho`,
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: { rascunho: samplePlantaWithGondola("C01") },
      });
      await app.inject({
        method: "POST",
        url: `/lojas/${lojaId}/planta/publicar`,
        headers: { authorization: `Bearer ${redeAToken}` },
      });
    }

    produtoCafeId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo_interno: "COD-01",
          nome: "Cafe Torrado 500g",
          marca: "Pilao",
          categoria: "Mercearia",
          eans: ["7891000100103"],
          sinonimos: ["cafe em po"],
        },
      })
    ).json().id as string;

    produtoArrozId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo_interno: "COD-02",
          nome: "Arroz Branco 5kg",
          marca: "Tio Joao",
          categoria: "Graos",
          eans: ["7891000200202"],
          sinonimos: ["arroz tipo 1"],
        },
      })
    ).json().id as string;
  });

  afterAll(async () => {
    await truncateAdminTables(db);
    await app.close();
    await db.close();
  });

  it("separa disponibilidade por Loja e Alocacoes N:N sem afetar outras Lojas nem versao_planta", async () => {
    // RBAC: Admin da Plataforma -> 403, Rede B -> 403, Operador A1 -> 403 em LJ-A2
    const deniedPlatform = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/catalogo`,
      headers: { authorization: `Bearer ${platformToken}` },
    });
    expect(deniedPlatform.statusCode).toBe(403);

    const deniedCrossRede = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/catalogo`,
      headers: { authorization: `Bearer ${redeBToken}` },
    });
    expect(deniedCrossRede.statusCode).toBe(403);

    const deniedUnassignedOp = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA2Id}/catalogo`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(deniedUnassignedOp.statusCode).toBe(403);

    // Query repetida -> 400
    const badQuery = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/catalogo?q=a&q=b`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(badQuery.statusCode).toBe(400);

    // Altera disponibilidade apenas na Loja A1 -> versao_catalogo = 1, A2 continua disponivel e v0
    const toggleA1 = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/catalogo/produtos/${produtoCafeId}/disponibilidade`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: { disponivel: false },
    });
    expect(toggleA1.statusCode).toBe(200);
    expect(toggleA1.json().versao_catalogo).toBe(1);
    expect(toggleA1.json().versao_planta).toBe(1);

    const catA1 = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/catalogo`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    const cafeA1 = (catA1.json().produtos as Array<{ id: string; disponivel_na_loja: boolean }>).find(
      (p) => p.id === produtoCafeId,
    );
    expect(cafeA1?.disponivel_na_loja).toBe(false);

    const catA2 = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA2Id}/catalogo`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(catA2.json().versao_catalogo).toBe(0);
    const cafeA2 = (catA2.json().produtos as Array<{ id: string; disponivel_na_loja: boolean }>).find(
      (p) => p.id === produtoCafeId,
    );
    expect(cafeA2?.disponivel_na_loja).toBe(true);

    // N:N: Cria Alocacao principal e secundaria para o mesmo Produto em duas Posicoes da Loja A1
    const createPrincipal = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: {
        produto_id: produtoCafeId,
        posicao_id: "gond-1:esquerda:1",
        tipo: "principal",
        dica: "altura dos olhos",
      },
    });
    expect(createPrincipal.statusCode).toBe(201);
    expect(createPrincipal.json().versao_catalogo).toBe(2);
    const principalId = createPrincipal.json().alocacao.id as string;

    const createSecundaria = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: {
        produto_id: produtoCafeId,
        posicao_id: "gond-1:direita:2",
        tipo: "secundaria",
        dica: "ponta do corredor",
      },
    });
    expect(createSecundaria.statusCode).toBe(201);
    expect(createSecundaria.json().versao_catalogo).toBe(3);

    // Busca por EAN usada pelo modo campo no corredor
    const byEan = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/catalogo/por-ean/7891000100103`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(byEan.statusCode).toBe(200);
    expect(byEan.json().produto.codigo_interno).toBe("COD-01");
    expect(byEan.json().alocacoes).toHaveLength(2);

    const notFoundEan = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/catalogo/por-ean/7899999999999`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(notFoundEan.statusCode).toBe(404);

    // Atualiza dica e tipo da Alocacao
    const updated = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/alocacoes/${principalId}`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: {
        tipo: "principal",
        dica: "nivel intermediario",
      },
    });
    expect(updated.statusCode).toBe(200);
    expect(updated.json().alocacao.dica).toBe("nivel intermediario");

    // Loja A2 nao recebeu nenhuma dessas Alocacoes
    const catA2After = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA2Id}/catalogo`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    const cafeA2After = (catA2After.json().produtos as Array<{ id: string; alocacoes: unknown[] }>).find(
      (p) => p.id === produtoCafeId,
    );
    expect(cafeA2After?.alocacoes).toEqual([]);

    // Rede B nao pode criar Alocacao usando Produto da Rede A na Loja B1
    const crossProduto = await app.inject({
      method: "POST",
      url: `/lojas/${lojaB1Id}/alocacoes`,
      headers: { authorization: `Bearer ${redeBToken}` },
      payload: {
        produto_id: produtoCafeId,
        posicao_id: "gond-1:esquerda:1",
        tipo: "principal",
      },
    });
    expect(crossProduto.statusCode).toBe(404);

    // versao_planta da Loja A1 permanece inalterada (1)
    const plantaRes = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(plantaRes.json().planta.versao_planta).toBe(1);
  });

  it("suporta CSV de Alocacoes por Loja com validacao de Posicao inexistente e rollback de 5 versoes em versao_catalogo", async () => {
    const modeloRes = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/alocacoes/csv/modelo`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(modeloRes.statusCode).toBe(200);
    expect(modeloRes.headers["content-type"]).toContain("text/csv");
    expect(modeloRes.body).toContain(
      "codigo_interno,disponivel,posicao_codigo,tipo,dica",
    );

    const badCsv = [
      "codigo_interno,disponivel,posicao_codigo,tipo,dica",
      "COD-01,true,C01-E01,principal,altura dos olhos",
      "COD-02,true,C99-X99,principal,nao existe",
      "COD-INEXISTENTE,false,C01-D01,secundaria,",
    ].join("\n");

    const previewBad = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes/csv/preview`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: { csv_content: badCsv },
    });
    expect(previewBad.statusCode).toBe(200);
    expect(previewBad.json().error_count).toBe(2);
    expect(previewBad.json().errors).toEqual([
      { line: 3, reason: expect.stringContaining("C99-X99") },
      { line: 4, reason: expect.stringContaining("COD-INEXISTENTE") },
    ]);

    const confirmBlocked = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes/csv/confirmar`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: { csv_content: badCsv },
    });
    expect(confirmBlocked.statusCode).toBe(422);

    // Gera 6 mutacoes de versao_catalogo: v1..v6 para testar retencao das ultimas 5 (v2..v6) e rollback
    // v1: CSV confirma COD-01 em C01-E01 (disponivel = true)
    const v1 = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes/csv/confirmar`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: {
        csv_content: [
          "codigo_interno,disponivel,posicao_codigo,tipo,dica",
          "COD-01,true,C01-E01,principal,altura dos olhos",
        ].join("\n"),
      },
    });
    expect(v1.statusCode).toBe(200);
    expect(v1.json().versao_catalogo).toBe(1);

    // v2: disponibiliza COD-02 como false na Loja A1
    const v2 = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/catalogo/produtos/${produtoArrozId}/disponibilidade`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: { disponivel: false },
    });
    expect(v2.json().versao_catalogo).toBe(2);

    // v3: cria Alocacao de COD-02 em C01-D01
    const v3 = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/alocacoes`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: {
        produto_id: produtoArrozId,
        posicao_id: "gond-1:direita:1",
        tipo: "secundaria",
        dica: "parte inferior",
      },
    });
    expect(v3.json().versao_catalogo).toBe(3);
    const arrozAlocId = v3.json().alocacao.id as string;

    // v4: atualiza dica de COD-02
    const v4 = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/alocacoes/${arrozAlocId}`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: { tipo: "principal", dica: "base da gondola" },
    });
    expect(v4.json().versao_catalogo).toBe(4);

    // v5: marca COD-02 disponivel = true
    const v5 = await app.inject({
      method: "PUT",
      url: `/lojas/${lojaA1Id}/catalogo/produtos/${produtoArrozId}/disponibilidade`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
      payload: { disponivel: true },
    });
    expect(v5.json().versao_catalogo).toBe(5);

    // v6: remove alocacao de COD-02
    const v6 = await app.inject({
      method: "DELETE",
      url: `/lojas/${lojaA1Id}/alocacoes/${arrozAlocId}`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(v6.statusCode).toBe(200);
    expect(v6.json().versao_catalogo).toBe(6);
    expect(
      (v6.json().versoes as Array<{ versao_catalogo: number }>).map(
        (v) => v.versao_catalogo,
      ),
    ).toEqual([6, 5, 4, 3, 2]);

    // Versao 1 foi podada -> 404; parametro 0 -> 400
    const prunedRollback = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/catalogo/rollback/1`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(prunedRollback.statusCode).toBe(404);

    const invalidRollback = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/catalogo/rollback/0`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(invalidRollback.statusCode).toBe(400);

    // Rollback para v3 restaura disponibilidade false e alocacao secundaria de COD-02, gerando v7
    const restored = await app.inject({
      method: "POST",
      url: `/lojas/${lojaA1Id}/catalogo/rollback/3`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(restored.statusCode).toBe(200);
    expect(restored.json().versao_catalogo).toBe(7);
    expect(restored.json().versao_restaurada_de).toBe(3);

    const afterRollback = restored.json().produtos as Array<{
      id: string;
      disponivel_na_loja: boolean;
      alocacoes: Array<{ tipo: string; dica: string | null }>;
    }>;
    const arrozRestored = afterRollback.find((p) => p.id === produtoArrozId);
    expect(arrozRestored?.disponivel_na_loja).toBe(false);
    expect(arrozRestored?.alocacoes).toEqual([
      expect.objectContaining({
        tipo: "secundaria",
        dica: "parte inferior",
      }),
    ]);

    // versao_planta nunca mudou com mutacoes ou rollback de catalogo
    const plantaRes = await app.inject({
      method: "GET",
      url: `/lojas/${lojaA1Id}/planta`,
      headers: { authorization: `Bearer ${operadorA1Token}` },
    });
    expect(plantaRes.json().planta.versao_planta).toBe(1);
  });
});
