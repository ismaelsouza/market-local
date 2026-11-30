import { gunzipSync } from "node:zlib";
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

function samplePlantaDocument(opts?: {
  corredor?: string;
  anchorCode?: string;
  gondolaLength?: number;
}) {
  const corredor = opts?.corredor ?? "C01";
  const anchorCode = opts?.anchorCode ?? "ANC-01";
  const length = opts?.gondolaLength ?? 4;
  return {
    schema_version: 1,
    georreferenciamento: {
      latitude: -23.55052,
      longitude: -46.633308,
      azimute: 90,
    },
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
        id: "sec-1",
        type: "section",
        x: 2,
        y: 2,
        width: 8,
        height: 6,
        nome: "Mercearia",
      },
      {
        id: "gond-1",
        type: "gondola_run",
        x: 3,
        y: 3,
        length,
        depth: 1,
        rotation: 0,
        corredor,
        modulos: 2,
        lados: "ambos",
        secao_id: "sec-1",
      },
      {
        id: "anc-1",
        type: "anchor",
        codigo: anchorCode,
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

describe("Endpoints publicos somente-leitura para sync offline do Comprador", () => {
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
  let redeAId = "";
  let redeBId = "";
  let lojaCentroId = "";
  let lojaBairroId = "";
  let lojaRascunhoId = "";
  let lojaSulId = "";
  let prodCafeId = "";
  let prodLeiteId = "";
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
    redeAId = redeA.id as string;

    const redeB = (
      await app.inject({
        method: "POST",
        url: "/redes",
        headers: { authorization: `Bearer ${platformToken}` },
        payload: { nome: "Rede Sul", slug: "rede-sul" },
      })
    ).json();
    redeBId = redeB.id as string;

    await app.inject({
      method: "POST",
      url: `/redes/${redeAId}/admins`,
      headers: { authorization: `Bearer ${platformToken}` },
      payload: { email: "admin.a@marketlocal.dev", password: "Password#123" },
    });
    await app.inject({
      method: "POST",
      url: `/redes/${redeBId}/admins`,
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

    // Loja Centro (proxima ao ponto de consulta -23.5505, -46.6333)
    lojaCentroId = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo: "LJ-01",
          nome: "Horizonte Centro",
          latitude: -23.55052,
          longitude: -46.633308,
        },
      })
    ).json().id as string;

    // Loja Bairro (~3.5 km distante)
    lojaBairroId = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo: "LJ-02",
          nome: "Horizonte Jardins",
          latitude: -23.568,
          longitude: -46.662,
        },
      })
    ).json().id as string;

    // Loja sem Planta publicada (apenas rascunho) -> nao deve aparecer em /stores
    lojaRascunhoId = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo: "LJ-03",
          nome: "Horizonte Rascunho",
          latitude: -23.551,
          longitude: -46.634,
        },
      })
    ).json().id as string;

    lojaSulId = (
      await app.inject({
        method: "POST",
        url: "/lojas",
        headers: { authorization: `Bearer ${redeBToken}` },
        payload: {
          codigo: "SUL-01",
          nome: "Sul Matriz",
          latitude: -23.555,
          longitude: -46.64,
        },
      })
    ).json().id as string;

    // Upload imagem de referencia na Loja Centro para garantir que nunca vaza no snapshot publico
    const refPng = await sharp({
      create: {
        width: 64,
        height: 64,
        channels: 3,
        background: { r: 230, g: 230, b: 230 },
      },
    })
      .png()
      .toBuffer();

    const uploadRef = await app.inject({
      method: "POST",
      url: `/lojas/${lojaCentroId}/planta/referencia-fundo`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        file_name: "planta-guia.png",
        content_type: "image/png",
        content_base64: refPng.toString("base64"),
      },
    });
    const refKey = uploadRef.json().storage_key as string;

    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaCentroId}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        rascunho: samplePlantaDocument({ corredor: "C01" }),
        referencia_fundo: {
          storage_key: refKey,
          file_name: "planta-guia.png",
          content_type: "image/png",
          opacity: 0.4,
          ponto_a_px: { x: 0, y: 0 },
          ponto_b_px: { x: 64, y: 0 },
          distancia_metros: 14,
          metros_por_pixel: 14 / 64,
        },
      },
    });
    await app.inject({
      method: "POST",
      url: `/lojas/${lojaCentroId}/planta/publicar`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });

    // Publica tambem Loja Bairro e Loja Sul
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaBairroId}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { rascunho: samplePlantaDocument({ corredor: "C02" }) },
    });
    await app.inject({
      method: "POST",
      url: `/lojas/${lojaBairroId}/planta/publicar`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });

    // Salva apenas rascunho na lojaRascunhoId (sem publicar)
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaRascunhoId}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { rascunho: samplePlantaDocument({ corredor: "C09" }) },
    });

    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaSulId}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeBToken}` },
      payload: { rascunho: samplePlantaDocument({ corredor: "C05" }) },
    });
    await app.inject({
      method: "POST",
      url: `/lojas/${lojaSulId}/planta/publicar`,
      headers: { authorization: `Bearer ${redeBToken}` },
    });

    // Catalogo da Rede Horizonte
    prodCafeId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo_interno: "COD-01",
          nome: "Café Torrado Especial 500g",
          marca: "Pilão",
          categoria: "Mercearia",
          eans: ["7891000100103"],
          sinonimos: ["cafe em po", "cafe expresso"],
        },
      })
    ).json().id as string;

    prodLeiteId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeAToken}` },
        payload: {
          codigo_interno: "COD-02",
          nome: "Leite Integral 1L",
          marca: "Itambé",
          categoria: "Laticínios",
          eans: ["7891000200202"],
          sinonimos: ["leite uht"],
        },
      })
    ).json().id as string;

    prodSulId = (
      await app.inject({
        method: "POST",
        url: "/catalogo/produtos",
        headers: { authorization: `Bearer ${redeBToken}` },
        payload: {
          codigo_interno: "SUL-99",
          nome: "Erva Mate 1kg",
          marca: "Gaucha",
          categoria: "Bebidas",
          eans: ["7899000900909"],
        },
      })
    ).json().id as string;

    // Upload foto em prodCafeId e prodSulId
    const prodImg = await sharp({
      create: {
        width: 400,
        height: 400,
        channels: 3,
        background: { r: 212, g: 255, b: 0 },
      },
    })
      .png()
      .toBuffer();

    await app.inject({
      method: "POST",
      url: `/catalogo/produtos/${prodCafeId}/foto`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        file_name: "cafe.png",
        content_type: "image/png",
        content_base64: prodImg.toString("base64"),
      },
    });
    await app.inject({
      method: "POST",
      url: `/catalogo/produtos/${prodSulId}/foto`,
      headers: { authorization: `Bearer ${redeBToken}` },
      payload: {
        file_name: "erva.png",
        content_type: "image/png",
        content_base64: prodImg.toString("base64"),
      },
    });

    // Aloca Cafe na Loja Centro e marca Leite como indisponivel na Loja Centro (disponivel na Bairro)
    await app.inject({
      method: "POST",
      url: `/lojas/${lojaCentroId}/alocacoes`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        produto_id: prodCafeId,
        posicao_id: "gond-1:esquerda:1",
        tipo: "principal",
        dica: "altura dos olhos",
      },
    });
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaCentroId}/catalogo/produtos/${prodLeiteId}/disponibilidade`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: { disponivel: false },
    });
  });

  afterAll(async () => {
    await truncateAdminTables(db);
    await app.close();
    await db.close();
  });

  it("lista apenas Lojas com Planta publicada sem exigir login e ordena por distancia GPS", async () => {
    const res = await app.inject({
      method: "GET",
      url: "/stores?lat=-23.5506&lon=-46.6334",
    });
    expect(res.statusCode).toBe(200);
    const stores = res.json().stores as Array<{
      loja_id: string;
      loja_codigo: string;
      rede_nome: string;
      distance_meters: number | null;
      versao_planta: number;
    }>;

    const ids = stores.map((s) => s.loja_id);
    expect(ids).toContain(lojaCentroId);
    expect(ids).toContain(lojaBairroId);
    expect(ids).toContain(lojaSulId);
    expect(ids).not.toContain(lojaRascunhoId);

    // Mais proxima primeiro: Centro (~12 m) antes de Sul (~800 m) e Bairro (~3500 m)
    expect(stores[0]?.loja_id).toBe(lojaCentroId);
    expect(stores[0]?.distance_meters).toBeLessThan(100);
    expect(stores[1]?.distance_meters).toBeGreaterThan(stores[0]!.distance_meters!);

    // Filtro por query ?q=
    const filtered = await app.inject({
      method: "GET",
      url: "/stores?q=Jardins",
    });
    expect(filtered.statusCode).toBe(200);
    expect(
      (filtered.json().stores as Array<{ loja_id: string }>).map((s) => s.loja_id),
    ).toEqual([lojaBairroId]);
  });

  it("entrega manifesto leve e reage com hash_planta apenas em publicacoes (nunca em rascunho)", async () => {
    const badId = await app.inject({
      method: "GET",
      url: "/stores/not-a-uuid/manifest",
    });
    expect(badId.statusCode).toBe(400);

    const unpublished = await app.inject({
      method: "GET",
      url: `/stores/${lojaRascunhoId}/manifest`,
    });
    expect(unpublished.statusCode).toBe(404);

    const man1 = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/manifest`,
    });
    expect(man1.statusCode).toBe(200);
    const body1 = man1.json();
    expect(body1).toMatchObject({
      loja_id: lojaCentroId,
      rede_id: redeAId,
      rede_nome: "Rede Horizonte",
      rede_slug: "rede-horizonte",
      loja_codigo: "LJ-01",
      loja_nome: "Horizonte Centro",
      versao_planta: 1,
      versao_catalogo: 2,
    });
    expect(body1.hash_planta).toMatch(/^[a-f0-9]{64}$/);
    expect(typeof body1.updated_at).toBe("string");

    // Editar rascunho SEM publicar nao altera versao_planta nem hash_planta
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaCentroId}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        rascunho: samplePlantaDocument({ corredor: "C99", gondolaLength: 6 }),
      },
    });
    const manAfterDraft = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/manifest`,
    });
    expect(manAfterDraft.json().versao_planta).toBe(1);
    expect(manAfterDraft.json().hash_planta).toBe(body1.hash_planta);

    // Publicar altera versao_planta para 2 e gera novo hash_planta
    await app.inject({
      method: "POST",
      url: `/lojas/${lojaCentroId}/planta/publicar`,
      headers: { authorization: `Bearer ${redeAToken}` },
    });
    const man2 = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/manifest`,
    });
    expect(man2.json().versao_planta).toBe(2);
    expect(man2.json().hash_planta).not.toBe(body1.hash_planta);
  });

  it("entrega snapshot publicado da Planta (com gzip, sem rascunho nem referencia_fundo) e catalogo publico com fotos isoladas por Rede", async () => {
    // Salva um rascunho nao publicado com corredor C88 para provar que GET /planta serve apenas a v1 publicada (C01)
    await app.inject({
      method: "PUT",
      url: `/lojas/${lojaCentroId}/planta/rascunho`,
      headers: { authorization: `Bearer ${redeAToken}` },
      payload: {
        rascunho: samplePlantaDocument({ corredor: "C88" }),
      },
    });

    const plantaGz = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/planta`,
      headers: { "accept-encoding": "gzip" },
    });
    expect(plantaGz.statusCode).toBe(200);
    expect(plantaGz.headers["content-encoding"]).toBe("gzip");
    expect(plantaGz.headers["vary"]).toContain("Accept-Encoding");

    const plantaJson = JSON.parse(gunzipSync(plantaGz.rawPayload).toString("utf8"));
    expect(plantaJson.versao_planta).toBe(1);
    expect(plantaJson.referencia_fundo).toBeUndefined();
    expect(plantaJson.documento.referencia_fundo).toBeUndefined();
    const gondBlocks = (plantaJson.documento.blocks as Array<{ type: string; corredor?: string }>).filter(
      (b) => b.type === "gondola_run",
    );
    expect(gondBlocks[0]?.corredor).toBe("C01");
    expect(plantaJson.posicoes[0]).toMatchObject({
      corredor: "C01",
      secao_id: "sec-1",
      secao_nome: "Mercearia",
    });

    // Catalogo publico da Loja Centro exclui Leite (disponivel=false) e inclui Cafe com URL publica de foto
    const catGz = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/catalogo`,
      headers: { "accept-encoding": "gzip" },
    });
    expect(catGz.statusCode).toBe(200);
    expect(catGz.headers["content-encoding"]).toBe("gzip");

    const catJson = JSON.parse(gunzipSync(catGz.rawPayload).toString("utf8"));
    expect(catJson.versao_catalogo).toBe(2);
    const produtosCentro = catJson.produtos as Array<{
      id: string;
      nome: string;
      foto_url: string | null;
      miniatura_url: string | null;
      alocacoes: Array<{ corredor: string; secao_nome: string | null; dica: string | null }>;
    }>;
    expect(produtosCentro.map((p) => p.id)).toEqual([prodCafeId]);
    expect(produtosCentro[0]?.foto_url).toBe(
      `/stores/${lojaCentroId}/produtos/${prodCafeId}/foto/original`,
    );
    expect(produtosCentro[0]?.miniatura_url).toBe(
      `/stores/${lojaCentroId}/produtos/${prodCafeId}/foto/miniatura`,
    );
    expect(produtosCentro[0]?.alocacoes[0]).toMatchObject({
      corredor: "C01",
      secao_nome: "Mercearia",
      dica: "altura dos olhos",
    });

    // Loja Bairro mantem Leite disponivel
    const catBairro = await app.inject({
      method: "GET",
      url: `/stores/${lojaBairroId}/catalogo`,
    });
    expect(
      (catBairro.json().produtos as Array<{ id: string }>).map((p) => p.id),
    ).toContain(prodLeiteId);

    // Download publico de miniatura WebP funciona sem auth e bloqueia produto de outra Rede
    const thumbRes = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/produtos/${prodCafeId}/foto/miniatura`,
    });
    expect(thumbRes.statusCode).toBe(200);
    expect(thumbRes.headers["content-type"]).toBe("image/webp");
    expect(thumbRes.headers["cache-control"]).toContain("max-age=");
    expect(thumbRes.rawPayload.length).toBeGreaterThan(20);

    const crossRedeThumb = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/produtos/${prodSulId}/foto/miniatura`,
    });
    expect(crossRedeThumb.statusCode).toBe(404);

    const badVariant = await app.inject({
      method: "GET",
      url: `/stores/${lojaCentroId}/produtos/${prodCafeId}/foto/invalida`,
    });
    expect(badVariant.statusCode).toBe(400);
  });
});
