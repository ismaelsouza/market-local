import sharp from "sharp";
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

describe("Catalogo base da Rede, fotos otimizadas S3/WebP e importacao CSV", () => {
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
  let operadorAToken = "";
  let redeBToken = "";
  let redeAId = "";
  let lojaA1Id = "";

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
      url: `/redes/${redeAId}/admins`,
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
    await app.close();
    await db.close();
  });

  it("cadastra Produto com codigo_interno unico na Rede, 0..N EANs e sinonimos, respeitando RBAC e isolamento multi-Rede", async () => {
    // Admin da Plataforma nao opera catalogo de Rede
    const deniedPlatform = await app.inject({
      method: "GET",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${platformToken}` },
    });
    expect(deniedPlatform.statusCode).toBe(403);

    // 0 EANs valido
    const semEan = await app.inject({
      method: "POST",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        codigo_interno: "INT-001",
        nome: "Pao Frances Fresco",
        marca: "Padaria Casa",
        categoria: "Padaria",
        eans: [],
        sinonimos: ["paozinho", "cacetinho"],
      },
    });
    expect(semEan.statusCode).toBe(201);
    expect(semEan.json().eans).toEqual([]);
    expect(semEan.json().sinonimos).toEqual(["paozinho", "cacetinho"]);

    // N EANs valido e duplicata bloqueada na mesma Rede
    const comVariosEans = await app.inject({
      method: "POST",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        codigo_interno: "INT-002",
        nome: "Cafe Torrado e Moido 500g",
        marca: "Pilao",
        categoria: "Mercearia",
        eans: ["7891000100103", "7891000100110"],
        sinonimos: ["cafe tradicional", "cafe em po"],
      },
    });
    expect(comVariosEans.statusCode).toBe(201);
    const cafeId = comVariosEans.json().id as string;
    expect(comVariosEans.json().eans).toEqual(["7891000100103", "7891000100110"]);

    const duplicateSameRede = await app.inject({
      method: "POST",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        codigo_interno: "INT-002",
        nome: "Outro Produto",
        eans: [],
        sinonimos: [],
      },
    });
    expect(duplicateSameRede.statusCode).toBe(409);
    expect(duplicateSameRede.json().code).toBe("DUPLICATE_CODIGO_INTERNO");

    // Mesmo codigo_interno permitido em outra Rede
    const sameCodeOtherRede = await app.inject({
      method: "POST",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${redeBToken}` },
      payload: {
        codigo_interno: "INT-002",
        nome: "Produto Rede Sul",
        eans: ["7891000100103"],
        sinonimos: [],
      },
    });
    expect(sameCodeOtherRede.statusCode).toBe(201);

    // Busca por sinonimo ou EAN na Rede A nao vaza para Rede B
    const buscaSinonimo = await app.inject({
      method: "GET",
      url: "/catalogo/produtos?q=cacetinho",
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(buscaSinonimo.statusCode).toBe(200);
    expect(buscaSinonimo.json().produtos).toHaveLength(1);
    expect(buscaSinonimo.json().produtos[0].codigo_interno).toBe("INT-001");

    const crossRedeRead = await app.inject({
      method: "GET",
      url: `/catalogo/produtos/${cafeId}`,
      headers: { authorization: `Bearer ${redeBToken}` },
    });
    expect(crossRedeRead.statusCode).toBe(404);

    // Parametro repetido ?q=a&q=b deve retornar 400 e nunca 500
    const badQuery = await app.inject({
      method: "GET",
      url: "/catalogo/produtos?q=a&q=b",
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(badQuery.statusCode).toBe(400);

    // Atualizacao do Produto troca EANs e disponivel
    const updated = await app.inject({
      method: "PUT",
      url: `/catalogo/produtos/${cafeId}`,
      headers: { authorization: `Bearer ${operadorAToken}` },
      payload: {
        codigo_interno: "INT-002",
        nome: "Cafe Extra Forte 500g",
        marca: "Pilao",
        categoria: "Mercearia",
        eans: ["7891000100998"],
        sinonimos: ["cafe forte"],
        disponivel: false,
      },
    });
    expect(updated.statusCode).toBe(200);
    expect(updated.json().nome).toBe("Cafe Extra Forte 500g");
    expect(updated.json().eans).toEqual(["7891000100998"]);
    expect(updated.json().disponivel).toBe(false);
  });

  it("otimiza foto para WebP original + miniatura 180 px no MinIO, valida formato/tamanho e isola leitura por Rede", async () => {
    const created = await app.inject({
      method: "POST",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        codigo_interno: "FOTO-01",
        nome: "Azeite Extra Virgem 500ml",
        eans: ["7896000000015"],
        sinonimos: ["azeite de oliva"],
      },
    });
    const produtoId = created.json().id as string;

    const samplePng = await sharp({
      create: {
        width: 800,
        height: 600,
        channels: 3,
        background: { r: 45, g: 120, b: 60 },
      },
    })
      .png()
      .toBuffer();

    const upload = await app.inject({
      method: "POST",
      url: `/catalogo/produtos/${produtoId}/foto`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        file_name: "azeite.png",
        content_type: "image/png",
        content_base64: samplePng.toString("base64"),
      },
    });
    expect(upload.statusCode).toBe(200);
    const produto = upload.json();
    expect(produto.foto_storage_key).toContain(redeAId);
    expect(produto.miniatura_storage_key).toContain("miniatura");
    expect(produto.foto_url).toBe(`/catalogo/produtos/${produtoId}/foto/original`);
    expect(produto.miniatura_url).toBe(
      `/catalogo/produtos/${produtoId}/foto/miniatura`,
    );

    const originalRes = await app.inject({
      method: "GET",
      url: produto.foto_url as string,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(originalRes.statusCode).toBe(200);
    expect(originalRes.headers["content-type"]).toBe("image/webp");
    const originalMeta = await sharp(originalRes.rawPayload).metadata();
    expect(originalMeta.format).toBe("webp");
    expect(originalMeta.width).toBe(800);

    const thumbRes = await app.inject({
      method: "GET",
      url: produto.miniatura_url as string,
      headers: { authorization: `Bearer ${operadorAToken}` },
    });
    expect(thumbRes.statusCode).toBe(200);
    expect(thumbRes.headers["content-type"]).toBe("image/webp");
    const thumbMeta = await sharp(thumbRes.rawPayload).metadata();
    expect(thumbMeta.format).toBe("webp");
    const longestThumbSide = Math.max(thumbMeta.width ?? 0, thumbMeta.height ?? 0);
    expect(longestThumbSide).toBeGreaterThanOrEqual(160);
    expect(longestThumbSide).toBeLessThanOrEqual(200);

    // Rede B nao acessa foto de Produto da Rede A
    const crossThumb = await app.inject({
      method: "GET",
      url: produto.miniatura_url as string,
      headers: { authorization: `Bearer ${redeBToken}` },
    });
    expect(crossThumb.statusCode).toBe(404);

    // Variante invalida -> 400 via Valibot
    const badVariant = await app.inject({
      method: "GET",
      url: `/catalogo/produtos/${produtoId}/foto/desconhecida`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(badVariant.statusCode).toBe(400);

    // Formato invalido -> 400
    const badFormat = await app.inject({
      method: "POST",
      url: `/catalogo/produtos/${produtoId}/foto`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        file_name: "doc.pdf",
        content_type: "application/pdf",
        content_base64: Buffer.from("%PDF-1.4").toString("base64"),
      },
    });
    expect(badFormat.statusCode).toBe(400);

    // Imagem acima do limite -> 413
    const oversized = Buffer.alloc(5 * 1024 * 1024 + 64, 1);
    const tooLarge = await app.inject({
      method: "POST",
      url: `/catalogo/produtos/${produtoId}/foto`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        file_name: "grande.png",
        content_type: "image/png",
        content_base64: oversized.toString("base64"),
      },
    });
    expect(tooLarge.statusCode).toBe(413);
  });

  it("gera planilha CSV modelo, lista erros linha a linha na pre-visualizacao e faz upsert idempotente sem excluir ausentes", async () => {
    // Cria produto previo ausente do CSV para garantir que nao sera excluido
    const preserved = await app.inject({
      method: "POST",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        codigo_interno: "PRESERVADO-99",
        nome: "Produto Anterior Preservado",
        eans: ["7891111111111"],
        sinonimos: ["antigo"],
      },
    });
    expect(preserved.statusCode).toBe(201);

    const modeloRes = await app.inject({
      method: "GET",
      url: "/catalogo/produtos/csv/modelo",
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(modeloRes.statusCode).toBe(200);
    expect(modeloRes.headers["content-type"]).toContain("text/csv");
    expect(modeloRes.body).toContain(
      "codigo_interno,nome,marca,categoria,eans,sinonimos",
    );

    const invalidCsv = [
      "codigo_interno,nome,marca,categoria,eans,sinonimos",
      "COD-10,Arroz Tipo 1 5kg,Tio Joao,Graos,7891234567895|7891234567896,arroz branco",
      ",Produto Sem Codigo,Marca X,Outros,7890000000001,",
      "COD-11,Produto EAN Ruim,Marca Y,Outros,ABC123,",
      "COD-10,Arroz Duplicado,Tio Joao,Graos,,",
    ].join("\n");

    const badPreview = await app.inject({
      method: "POST",
      url: "/catalogo/produtos/csv/preview",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { csv_content: invalidCsv },
    });
    expect(badPreview.statusCode).toBe(200);
    const previewBody = badPreview.json();
    expect(previewBody.total_rows).toBe(4);
    expect(previewBody.valid_count).toBe(1);
    expect(previewBody.error_count).toBe(3);
    expect(previewBody.errors).toEqual([
      { line: 3, reason: expect.stringContaining("codigo_interno") },
      { line: 4, reason: expect.stringContaining("EAN") },
      { line: 5, reason: expect.stringContaining("duplicado") },
    ]);

    const blockedConfirm = await app.inject({
      method: "POST",
      url: "/catalogo/produtos/csv/confirmar",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { csv_content: invalidCsv },
    });
    expect(blockedConfirm.statusCode).toBe(422);

    const validCsv = [
      "codigo_interno,nome,marca,categoria,eans,sinonimos",
      "COD-10,Arroz Tipo 1 5kg,Tio Joao,Graos,7891234567895|7891234567896,arroz branco|pacote 5kg",
      "COD-20,Feijao Carioca 1kg,Camil,Graos,7896006700019,feijao claro",
    ].join("\n");

    const confirm1 = await app.inject({
      method: "POST",
      url: "/catalogo/produtos/csv/confirmar",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { csv_content: validCsv },
    });
    expect(confirm1.statusCode).toBe(200);
    expect(confirm1.json()).toEqual({
      imported_count: 2,
      created_count: 2,
      updated_count: 0,
    });

    // Reenvio idempotente do mesmo CSV atualiza sem duplicar
    const confirm2 = await app.inject({
      method: "POST",
      url: "/catalogo/produtos/csv/confirmar",
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { csv_content: validCsv },
    });
    expect(confirm2.statusCode).toBe(200);
    expect(confirm2.json()).toEqual({
      imported_count: 2,
      created_count: 0,
      updated_count: 2,
    });

    const listed = await app.inject({
      method: "GET",
      url: "/catalogo/produtos",
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    expect(listed.statusCode).toBe(200);
    const codigos = (listed.json().produtos as Array<{ codigo_interno: string }>).map(
      (p) => p.codigo_interno,
    );
    expect(codigos).toContain("PRESERVADO-99");
    expect(codigos).toContain("COD-10");
    expect(codigos).toContain("COD-20");
    expect(codigos).toHaveLength(3);
  });
});
