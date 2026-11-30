import { createHash } from "node:crypto";
import type { DatabaseClient } from "../infra/database.js";
import type { ObjectStorage } from "../infra/object-storage.js";
import { err, ok, type Result } from "../types/result.js";
import { loadEansByProdutoIds } from "./catalogo-shared.js";
import {
  generatePosicoes,
  type GeorreferenciamentoAfim,
  type PlantaDocument,
} from "./planta-engine.js";

export interface PublicStoreError {
  readonly statusCode: 400 | 404 | 502;
  readonly message: string;
}

export interface PublicStoreSummary {
  readonly loja_id: string;
  readonly rede_id: string;
  readonly rede_nome: string;
  readonly rede_slug: string;
  readonly loja_codigo: string;
  readonly loja_nome: string;
  readonly latitude: number | null;
  readonly longitude: number | null;
  readonly versao_planta: number;
  readonly versao_catalogo: number;
  readonly distance_meters: number | null;
}

export interface PublicStoreManifest {
  readonly loja_id: string;
  readonly rede_id: string;
  readonly rede_nome: string;
  readonly rede_slug: string;
  readonly loja_codigo: string;
  readonly loja_nome: string;
  readonly latitude: number | null;
  readonly longitude: number | null;
  readonly versao_planta: number;
  readonly versao_catalogo: number;
  readonly hash_planta: string;
  readonly updated_at: string;
}

export interface PublicPosicaoRecord {
  readonly id: string;
  readonly gondola_id: string;
  readonly codigo: string;
  readonly corredor: string;
  readonly lado: string;
  readonly secao_id: string | null;
  readonly secao_nome: string | null;
  readonly x: number;
  readonly y: number;
  readonly parada_x: number;
  readonly parada_y: number;
}

export interface PublicPlantaSnapshot {
  readonly loja_id: string;
  readonly rede_id: string;
  readonly versao_planta: number;
  readonly hash_planta: string;
  readonly georreferenciamento: GeorreferenciamentoAfim | null;
  readonly documento: PlantaDocument;
  readonly posicoes: PublicPosicaoRecord[];
}

export interface PublicAlocacaoRecord {
  readonly id: string;
  readonly posicao_id: string;
  readonly posicao_codigo: string;
  readonly corredor: string;
  readonly lado: string;
  readonly secao_id: string | null;
  readonly secao_nome: string | null;
  readonly tipo: "principal" | "secundaria";
  readonly dica: string | null;
}

export interface PublicProdutoRecord {
  readonly id: string;
  readonly codigo_interno: string;
  readonly nome: string;
  readonly marca: string | null;
  readonly categoria: string | null;
  readonly sinonimos: string[];
  readonly eans: string[];
  readonly foto_url: string | null;
  readonly miniatura_url: string | null;
  readonly alocacoes: PublicAlocacaoRecord[];
}

export interface PublicCatalogoSnapshot {
  readonly loja_id: string;
  readonly rede_id: string;
  readonly versao_catalogo: number;
  readonly versao_planta: number;
  readonly produtos: PublicProdutoRecord[];
}

interface StoreListSqlRow {
  loja_id: string;
  rede_id: string;
  rede_nome: string;
  rede_slug: string;
  loja_codigo: string;
  loja_nome: string;
  latitude: number | null;
  longitude: number | null;
  versao_planta: number;
  versao_catalogo: number;
}

interface PublishedPlantaSqlRow extends StoreListSqlRow {
  planta_id: string;
  snapshot: unknown;
  georref_lat: number | null;
  georref_lon: number | null;
  georref_azimute: number | null;
  publicada_em: Date;
  catalogo_publicada_em: Date | null;
}

function haversineMeters(
  lat1: number,
  lon1: number,
  lat2: number,
  lon2: number,
): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const earthRadiusM = 6_371_000;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLon / 2) *
      Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return Math.round(earthRadiusM * c * 100) / 100;
}

function sanitizePublishedDocument(raw: unknown): PlantaDocument {
  const doc = raw as PlantaDocument & { referencia_fundo?: unknown };
  const { referencia_fundo: _ignored, ...rest } = doc;
  return rest;
}

function computePlantaHash(doc: PlantaDocument): string {
  return createHash("sha256").update(JSON.stringify(doc)).digest("hex");
}

function buildSectionNameMap(doc: PlantaDocument): Map<string, string> {
  const map = new Map<string, string>();
  for (const block of doc.blocks) {
    if (block.type === "section") {
      map.set(block.id, block.nome);
    }
  }
  return map;
}

export class PublicStoreService {
  constructor(
    private readonly database: DatabaseClient,
    private readonly objectStorage: ObjectStorage,
  ) {}

  async listStores(params: {
    lat?: number | undefined;
    lon?: number | undefined;
    query?: string | undefined;
  }): Promise<PublicStoreSummary[]> {
    const sqlParams: unknown[] = [];
    const whereParts: string[] = ["p.ativa = TRUE", "p.versao_planta > 0"];

    const q = params.query?.trim() ?? "";
    if (q.length > 0) {
      sqlParams.push(`%${q}%`);
      const idx = sqlParams.length;
      whereParts.push(
        `(l.nome ILIKE $${idx} OR l.codigo ILIKE $${idx} OR r.nome ILIKE $${idx})`,
      );
    }

    const res = await this.database.query<StoreListSqlRow>(
      `SELECT l.id AS loja_id,
              l.rede_id,
              r.nome AS rede_nome,
              r.slug AS rede_slug,
              l.codigo AS loja_codigo,
              l.nome AS loja_nome,
              l.latitude,
              l.longitude,
              p.versao_planta,
              l.versao_catalogo
         FROM lojas l
         JOIN redes r ON r.id = l.rede_id
         JOIN plantas p ON p.loja_id = l.id
        WHERE ${whereParts.join(" AND ")}
        ORDER BY r.nome ASC, l.nome ASC`,
      sqlParams,
    );

    const hasUserGeo =
      params.lat !== undefined &&
      params.lon !== undefined &&
      Number.isFinite(params.lat) &&
      Number.isFinite(params.lon);

    const items: PublicStoreSummary[] = res.rows.map((row) => {
      const distanceMeters =
        hasUserGeo && row.latitude !== null && row.longitude !== null
          ? haversineMeters(
              params.lat!,
              params.lon!,
              row.latitude,
              row.longitude,
            )
          : null;
      return {
        loja_id: row.loja_id,
        rede_id: row.rede_id,
        rede_nome: row.rede_nome,
        rede_slug: row.rede_slug,
        loja_codigo: row.loja_codigo,
        loja_nome: row.loja_nome,
        latitude: row.latitude,
        longitude: row.longitude,
        versao_planta: row.versao_planta,
        versao_catalogo: row.versao_catalogo,
        distance_meters: distanceMeters,
      };
    });

    if (hasUserGeo) {
      items.sort((a, b) => {
        if (a.distance_meters !== null && b.distance_meters !== null) {
          return a.distance_meters - b.distance_meters;
        }
        if (a.distance_meters !== null) return -1;
        if (b.distance_meters !== null) return 1;
        return a.loja_nome.localeCompare(b.loja_nome);
      });
    }

    return items;
  }

  async getManifest(
    lojaId: string,
  ): Promise<Result<PublicStoreManifest, PublicStoreError>> {
    const published = await this.loadPublishedPlanta(lojaId);
    if (!published) {
      return err({
        statusCode: 404,
        message: "Loja nao encontrada ou sem Planta publicada.",
      });
    }

    const cleanDoc = sanitizePublishedDocument(published.snapshot);
    const hashPlanta = computePlantaHash(cleanDoc);
    const updatedAt =
      published.catalogo_publicada_em &&
      published.catalogo_publicada_em > published.publicada_em
        ? published.catalogo_publicada_em
        : published.publicada_em;

    return ok({
      loja_id: published.loja_id,
      rede_id: published.rede_id,
      rede_nome: published.rede_nome,
      rede_slug: published.rede_slug,
      loja_codigo: published.loja_codigo,
      loja_nome: published.loja_nome,
      latitude: published.latitude,
      longitude: published.longitude,
      versao_planta: published.versao_planta,
      versao_catalogo: published.versao_catalogo,
      hash_planta: hashPlanta,
      updated_at: updatedAt.toISOString(),
    });
  }

  async getPlantaSnapshot(
    lojaId: string,
  ): Promise<Result<PublicPlantaSnapshot, PublicStoreError>> {
    const published = await this.loadPublishedPlanta(lojaId);
    if (!published) {
      return err({
        statusCode: 404,
        message: "Loja nao encontrada ou sem Planta publicada.",
      });
    }

    const cleanDoc = sanitizePublishedDocument(published.snapshot);
    const hashPlanta = computePlantaHash(cleanDoc);
    const sectionNames = buildSectionNameMap(cleanDoc);
    const georref: GeorreferenciamentoAfim | null =
      published.georref_lat !== null &&
      published.georref_lon !== null &&
      published.georref_azimute !== null
        ? {
            latitude: published.georref_lat,
            longitude: published.georref_lon,
            azimute: published.georref_azimute,
          }
        : cleanDoc.georreferenciamento ?? null;

    const posicoes: PublicPosicaoRecord[] = generatePosicoes(cleanDoc).map(
      (pos) => ({
        id: pos.id,
        gondola_id: pos.gondola_id,
        codigo: pos.codigo,
        corredor: pos.corredor,
        lado: pos.lado,
        secao_id: pos.secao_id ?? null,
        secao_nome: pos.secao_id
          ? sectionNames.get(pos.secao_id) ?? null
          : null,
        x: pos.ponto.x,
        y: pos.ponto.y,
        parada_x: pos.parada.x,
        parada_y: pos.parada.y,
      }),
    );

    return ok({
      loja_id: published.loja_id,
      rede_id: published.rede_id,
      versao_planta: published.versao_planta,
      hash_planta: hashPlanta,
      georreferenciamento: georref,
      documento: cleanDoc,
      posicoes,
    });
  }

  async getCatalogoSnapshot(
    lojaId: string,
  ): Promise<Result<PublicCatalogoSnapshot, PublicStoreError>> {
    const published = await this.loadPublishedPlanta(lojaId);
    if (!published) {
      return err({
        statusCode: 404,
        message: "Loja nao encontrada ou sem Planta publicada.",
      });
    }

    const cleanDoc = sanitizePublishedDocument(published.snapshot);
    const sectionNames = buildSectionNameMap(cleanDoc);
    const publishedPosicoesById = new Map(
      generatePosicoes(cleanDoc).map((pos) => [pos.id, pos]),
    );

    const produtosRes = await this.database.query<{
      id: string;
      codigo_interno: string;
      nome: string;
      marca: string | null;
      categoria: string | null;
      sinonimos: string[] | null;
      foto_storage_key: string | null;
      miniatura_storage_key: string | null;
    }>(
      `SELECT p.id,
              p.codigo_interno,
              p.nome,
              p.marca,
              p.categoria,
              p.sinonimos,
              p.foto_storage_key,
              p.miniatura_storage_key
         FROM produtos p
         LEFT JOIN loja_produtos lp
           ON lp.produto_id = p.id AND lp.loja_id = $1
        WHERE p.rede_id = $2
          AND COALESCE(lp.disponivel, p.disponivel) = TRUE
        ORDER BY p.nome ASC, p.codigo_interno ASC`,
      [lojaId, published.rede_id],
    );

    const produtoIds = produtosRes.rows.map((r) => r.id);
    const eansMap = await loadEansByProdutoIds(
      this.database,
      published.rede_id,
      produtoIds,
    );

    const alocacoesMap = new Map<string, PublicAlocacaoRecord[]>();
    if (produtoIds.length > 0) {
      const alRes = await this.database.query<{
        id: string;
        produto_id: string;
        posicao_id: string;
        tipo: string;
        dica: string | null;
      }>(
        `SELECT a.id,
                a.produto_id,
                a.posicao_id,
                a.tipo,
                a.dica
           FROM alocacoes a
          WHERE a.planta_id = $1
            AND a.produto_id = ANY($2::uuid[])
          ORDER BY CASE WHEN a.tipo = 'principal' THEN 0 ELSE 1 END, a.posicao_id ASC`,
        [published.planta_id, produtoIds],
      );

      for (const row of alRes.rows) {
        const publishedPos = publishedPosicoesById.get(row.posicao_id);
        if (!publishedPos) {
          continue;
        }
        const secaoId = publishedPos.secao_id ?? null;
        const list = alocacoesMap.get(row.produto_id) ?? [];
        list.push({
          id: row.id,
          posicao_id: row.posicao_id,
          posicao_codigo: publishedPos.codigo,
          corredor: publishedPos.corredor,
          lado: publishedPos.lado,
          secao_id: secaoId,
          secao_nome: secaoId ? sectionNames.get(secaoId) ?? null : null,
          tipo: row.tipo === "secundaria" ? "secundaria" : "principal",
          dica: row.dica,
        });
        alocacoesMap.set(row.produto_id, list);
      }
      for (const list of alocacoesMap.values()) {
        list.sort((a, b) => {
          if (a.tipo !== b.tipo) {
            return a.tipo === "principal" ? -1 : 1;
          }
          return a.posicao_codigo.localeCompare(b.posicao_codigo);
        });
      }
    }

    const produtos: PublicProdutoRecord[] = produtosRes.rows.map((row) => ({
      id: row.id,
      codigo_interno: row.codigo_interno,
      nome: row.nome,
      marca: row.marca,
      categoria: row.categoria,
      sinonimos: row.sinonimos ?? [],
      eans: eansMap.get(row.id) ?? [],
      foto_url: row.foto_storage_key
        ? `/stores/${lojaId}/produtos/${row.id}/foto/original`
        : null,
      miniatura_url: row.miniatura_storage_key
        ? `/stores/${lojaId}/produtos/${row.id}/foto/miniatura`
        : null,
      alocacoes: alocacoesMap.get(row.id) ?? [],
    }));

    return ok({
      loja_id: published.loja_id,
      rede_id: published.rede_id,
      versao_catalogo: published.versao_catalogo,
      versao_planta: published.versao_planta,
      produtos,
    });
  }

  async downloadPublicFoto(
    lojaId: string,
    produtoId: string,
    variant: "original" | "miniatura",
  ): Promise<
    Result<
      { body: Uint8Array; contentType: string; redeId: string },
      PublicStoreError
    >
  > {
    const res = await this.database.query<{
      rede_id: string;
      foto_storage_key: string | null;
      miniatura_storage_key: string | null;
    }>(
      `SELECT l.rede_id, p.foto_storage_key, p.miniatura_storage_key
         FROM lojas l
         JOIN produtos p
           ON p.id = $2 AND p.rede_id = l.rede_id
        WHERE l.id = $1
        LIMIT 1`,
      [lojaId, produtoId],
    );

    const row = res.rows[0];
    if (!row) {
      return err({
        statusCode: 404,
        message: "Produto nao encontrado para esta Loja.",
      });
    }

    const storageKey =
      variant === "miniatura" ? row.miniatura_storage_key : row.foto_storage_key;
    if (!storageKey) {
      return err({
        statusCode: 404,
        message: "Foto nao cadastrada para este Produto.",
      });
    }

    const obj = await this.objectStorage.getObject(storageKey);
    if (!obj.success) {
      return err({
        statusCode: 404,
        message: "Arquivo de foto nao encontrado.",
      });
    }

    return ok({
      body: obj.data.body,
      contentType: obj.data.contentType,
      redeId: row.rede_id,
    });
  }

  private async loadPublishedPlanta(
    lojaId: string,
  ): Promise<PublishedPlantaSqlRow | null> {
    const res = await this.database.query<PublishedPlantaSqlRow>(
      `SELECT l.id AS loja_id,
              l.rede_id,
              r.nome AS rede_nome,
              r.slug AS rede_slug,
              l.codigo AS loja_codigo,
              l.nome AS loja_nome,
              l.latitude,
              l.longitude,
              p.id AS planta_id,
              p.versao_planta,
              l.versao_catalogo,
              pv.snapshot,
              pv.georref_lat,
              pv.georref_lon,
              pv.georref_azimute,
              pv.publicada_em,
              (
                SELECT MAX(cv.publicada_em)
                  FROM catalogo_versoes cv
                 WHERE cv.loja_id = l.id
              ) AS catalogo_publicada_em
         FROM lojas l
         JOIN redes r ON r.id = l.rede_id
         JOIN plantas p ON p.loja_id = l.id AND p.ativa = TRUE
         JOIN planta_versoes pv
           ON pv.planta_id = p.id AND pv.versao_planta = p.versao_planta
        WHERE l.id = $1 AND p.versao_planta > 0
        LIMIT 1`,
      [lojaId],
    );
    return res.rows[0] ?? null;
  }
}
