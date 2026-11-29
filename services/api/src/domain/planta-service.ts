import { randomUUID } from "node:crypto";
import * as v from "valibot";
import {
  firstRowOrThrow,
  type DatabaseClient,
  type SqlExecutor,
} from "../infra/database.js";
import type { ObjectStorage } from "../infra/object-storage.js";
import { err, ok, type Result } from "../types/result.js";
import type { AprilTagFamilyName } from "./apriltag3.js";
import { authorizeLojaAccess } from "./loja-access.js";
import {
  generateAnchorsPdf,
  generateEntryPosterPdf,
  type PrintableAnchorItem,
} from "./pdf-generator.js";
import {
  generatePosicoes,
  PlantaDocumentSchema,
  ReferenciaFundoSchema,
  snapPlantaDocument,
  validatePlantaDocument,
  type AnchorBlock,
  type GeneratedPosicao,
  type GeorreferenciamentoAfim,
  type PlantaDocument,
  type ReferenciaFundoCalibracao,
  type ValidationReport,
} from "./planta-engine.js";
import type { AuthenticatedPrincipal } from "./roles.js";

const MAX_REFERENCE_BYTES = 10 * 1024 * 1024;
const MAX_KEPT_VERSIONS = 5;

const ALLOWED_REFERENCE_EXT: Record<string, string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "application/pdf": "pdf",
};

function isValidLojaReferenceStorageKey(lojaId: string, storageKey: string): boolean {
  const prefix = `lojas/${lojaId}/referencia-fundo/`;
  if (!storageKey.startsWith(prefix)) {
    return false;
  }
  const rest = storageKey.slice(prefix.length);
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.(png|jpg|pdf)$/i.test(
    rest,
  );
}

export type PlantaRecord = {
  id: string;
  loja_id: string;
  nome: string;
  andar: number;
  ordem: number;
  ativa: boolean;
  versao_planta: number;
  georreferenciamento: GeorreferenciamentoAfim | null;
  referencia_fundo: ReferenciaFundoCalibracao | null;
  rascunho: PlantaDocument;
  posicoes: GeneratedPosicao[];
  updated_at: string;
  created_at: string;
};

export type PlantaVersaoSummary = {
  id: string;
  planta_id: string;
  versao_planta: number;
  publicada_por: string | null;
  publicada_em: string;
};

export type PlantaDomainError = {
  statusCode: 400 | 403 | 404 | 409 | 422 | 502;
  message: string;
  code?: string;
  impacted_produtos_count?: number;
  removed_posicao_ids?: string[];
  validation?: ValidationReport;
};

type PlantaRow = {
  id: string;
  loja_id: string;
  nome: string;
  andar: number;
  ordem: number;
  ativa: boolean;
  versao_planta: number;
  georref_lat: number | null;
  georref_lon: number | null;
  georref_azimute: number | null;
  referencia_fundo: unknown;
  rascunho: unknown;
  updated_at: Date;
  created_at: Date;
};

type PlantaVersaoRow = {
  id: string;
  planta_id: string;
  versao_planta: number;
  publicada_por: string | null;
  publicada_em: Date;
};

type PlantaSnapshotRow = {
  versao_planta: number;
  snapshot: unknown;
  georref_lat: number | null;
  georref_lon: number | null;
  georref_azimute: number | null;
};

type AnchorCodigoRow = {
  id: string;
  loja_id: string;
  anchor_block_id: string;
  codigo: string;
  tag_family: AprilTagFamilyName;
  tag_id: number;
  ativa: boolean;
};

async function listRetiredAnchorCodes(
  executor: SqlExecutor,
  lojaId: string,
): Promise<string[]> {
  const res = await executor.query<{ codigo: string }>(
    `SELECT codigo
     FROM loja_ancora_codigos
     WHERE loja_id = $1 AND ativa = FALSE
     ORDER BY codigo`,
    [lojaId],
  );
  return res.rows.map((r) => r.codigo);
}

async function syncAnchorCodes(
  tx: SqlExecutor,
  lojaId: string,
  doc: PlantaDocument,
): Promise<Result<PlantaDocument, PlantaDomainError>> {
  const existingRes = await tx.query<AnchorCodigoRow>(
    `SELECT id, loja_id, anchor_block_id, codigo, tag_family, tag_id, ativa
     FROM loja_ancora_codigos
     WHERE loja_id = $1
     FOR UPDATE`,
    [lojaId],
  );

  const byCode = new Map<string, AnchorCodigoRow>();
  const usedTagIdsByFamily = new Map<AprilTagFamilyName, Map<number, string>>([
    ["tagStandard41h12", new Map()],
    ["tag36h11", new Map()],
  ]);

  for (const row of existingRes.rows) {
    const norm = row.codigo.trim().toUpperCase();
    byCode.set(norm, row);
    usedTagIdsByFamily.get(row.tag_family)?.set(row.tag_id, norm);
  }

  const seenDocCodes = new Set<string>();
  const nextBlocks = [];

  for (const block of doc.blocks) {
    if (block.type !== "anchor") {
      nextBlocks.push(block);
      continue;
    }

    const normCode = block.codigo.trim().toUpperCase();
    if (seenDocCodes.has(normCode)) {
      return err({
        statusCode: 409,
        code: "ANCHOR_CODE_REUSE_FORBIDDEN",
        message: `Codigo de Ancora ${normCode} duplicado na Planta.`,
      });
    }
    seenDocCodes.add(normCode);

    const existing = byCode.get(normCode);
    if (existing) {
      if (!existing.ativa && (block.ativa || existing.anchor_block_id !== block.id)) {
        return err({
          statusCode: 409,
          code: "ANCHOR_CODE_REUSE_FORBIDDEN",
          message: `Codigo de Ancora ${normCode} foi desativado nesta Loja e nao pode ser reutilizado.`,
        });
      }
      if (existing.ativa && existing.anchor_block_id !== block.id) {
        return err({
          statusCode: 409,
          code: "ANCHOR_CODE_REUSE_FORBIDDEN",
          message: `Codigo de Ancora ${normCode} ja esta associado a outra Ancora nesta Loja.`,
        });
      }
    }

    const family: AprilTagFamilyName = block.familia ?? "tagStandard41h12";
    const familyMap = usedTagIdsByFamily.get(family) ?? new Map<number, string>();
    usedTagIdsByFamily.set(family, familyMap);

    let resolvedTagId = block.tag_id;
    if (resolvedTagId === undefined) {
      if (existing && existing.tag_family === family) {
        resolvedTagId = existing.tag_id;
      } else {
        let candidate = 1;
        while (familyMap.has(candidate) && candidate < 63) {
          candidate++;
        }
        if (familyMap.has(candidate)) {
          return err({
            statusCode: 409,
            code: "ANCHOR_CODE_REUSE_FORBIDDEN",
            message: `Limite de identificadores fisicos atingido para ${family} nesta Loja.`,
          });
        }
        resolvedTagId = candidate;
      }
    } else {
      const ownerCode = familyMap.get(resolvedTagId);
      if (ownerCode !== undefined && ownerCode !== normCode) {
        return err({
          statusCode: 409,
          code: "ANCHOR_CODE_REUSE_FORBIDDEN",
          message: `Tag ID ${resolvedTagId} (${family}) ja foi emitido para ${ownerCode} nesta Loja.`,
        });
      }
    }

    familyMap.set(resolvedTagId, normCode);

    await tx.query(
      `INSERT INTO loja_ancora_codigos (
         loja_id, anchor_block_id, codigo, tag_family, tag_id, ativa, desativada_em
       )
       VALUES ($1, $2, $3, $4, $5, $6, CASE WHEN $6 THEN NULL ELSE now() END)
       ON CONFLICT (loja_id, codigo) DO UPDATE SET
         anchor_block_id = EXCLUDED.anchor_block_id,
         tag_family = EXCLUDED.tag_family,
         tag_id = EXCLUDED.tag_id,
         ativa = loja_ancora_codigos.ativa AND EXCLUDED.ativa,
         desativada_em = CASE
           WHEN loja_ancora_codigos.ativa AND EXCLUDED.ativa THEN NULL
           ELSE COALESCE(loja_ancora_codigos.desativada_em, now())
         END`,
      [lojaId, block.id, normCode, family, resolvedTagId, block.ativa],
    );

    const normalizedAnchor: AnchorBlock = {
      ...block,
      codigo: normCode,
      familia: family,
      tamanho_cm: block.tamanho_cm ?? 14,
      tag_id: resolvedTagId,
    };
    nextBlocks.push(normalizedAnchor);
  }

  return ok({
    ...doc,
    blocks: nextBlocks,
  });
}

function parseDocumentFromJson(raw: unknown): PlantaDocument {
  const parsed = v.safeParse(PlantaDocumentSchema, raw);
  if (!parsed.success) {
    throw new Error("Documento JSONB da Planta corrompido na base");
  }
  return snapPlantaDocument(parsed.output);
}

function parseReferenceFromJson(raw: unknown): ReferenciaFundoCalibracao | null {
  if (raw === null || raw === undefined) return null;
  const parsed = v.safeParse(ReferenciaFundoSchema, raw);
  return parsed.success ? parsed.output : null;
}

function rowToGeoref(row: {
  georref_lat: number | null;
  georref_lon: number | null;
  georref_azimute: number | null;
}): GeorreferenciamentoAfim | null {
  if (
    row.georref_lat !== null &&
    row.georref_lon !== null &&
    row.georref_azimute !== null
  ) {
    return {
      latitude: row.georref_lat,
      longitude: row.georref_lon,
      azimute: row.georref_azimute,
    };
  }
  return null;
}

function toPlantaRecord(row: PlantaRow): PlantaRecord {
  const doc = parseDocumentFromJson(row.rascunho);
  const georef = rowToGeoref(row) ?? doc.georreferenciamento ?? null;
  const rascunhoWithGeoref: PlantaDocument = georef
    ? { ...doc, georreferenciamento: georef }
    : { schema_version: doc.schema_version, blocks: doc.blocks };

  return {
    id: row.id,
    loja_id: row.loja_id,
    nome: row.nome,
    andar: row.andar,
    ordem: row.ordem,
    ativa: row.ativa,
    versao_planta: row.versao_planta,
    georreferenciamento: georef,
    referencia_fundo: parseReferenceFromJson(row.referencia_fundo),
    rascunho: rascunhoWithGeoref,
    posicoes: generatePosicoes(rascunhoWithGeoref),
    updated_at: row.updated_at.toISOString(),
    created_at: row.created_at.toISOString(),
  };
}

function toVersaoSummary(row: PlantaVersaoRow): PlantaVersaoSummary {
  return {
    id: row.id,
    planta_id: row.planta_id,
    versao_planta: row.versao_planta,
    publicada_por: row.publicada_por,
    publicada_em: row.publicada_em.toISOString(),
  };
}

function stripReferenceForSnapshot(doc: PlantaDocument): PlantaDocument {
  return snapPlantaDocument({
    schema_version: doc.schema_version,
    blocks: doc.blocks,
    ...(doc.georreferenciamento
      ? { georreferenciamento: doc.georreferenciamento }
      : {}),
  });
}

async function listPlantaVersions(
  executor: SqlExecutor,
  plantaId: string,
): Promise<PlantaVersaoSummary[]> {
  const res = await executor.query<PlantaVersaoRow>(
    `SELECT id, planta_id, versao_planta, publicada_por, publicada_em
     FROM planta_versoes
     WHERE planta_id = $1
     ORDER BY versao_planta DESC
     LIMIT $2`,
    [plantaId, MAX_KEPT_VERSIONS],
  );
  return res.rows.map(toVersaoSummary);
}

async function pruneOldVersions(
  tx: SqlExecutor,
  plantaId: string,
): Promise<void> {
  await tx.query(
    `DELETE FROM planta_versoes
     WHERE planta_id = $1
       AND id NOT IN (
         SELECT id
         FROM planta_versoes
         WHERE planta_id = $1
         ORDER BY versao_planta DESC
         LIMIT $2
       )`,
    [plantaId, MAX_KEPT_VERSIONS],
  );
}

async function countImpactedProdutos(
  executor: SqlExecutor,
  plantaId: string,
  posicaoIds: readonly string[],
): Promise<number> {
  if (posicaoIds.length === 0) return 0;
  const res = await executor.query<{ total: string }>(
    `SELECT COUNT(DISTINCT produto_id)::text AS total
     FROM alocacoes
     WHERE planta_id = $1 AND posicao_id = ANY($2::text[])`,
    [plantaId, posicaoIds],
  );
  return Number.parseInt(res.rows[0]?.total ?? "0", 10);
}

async function syncPosicoes(
  tx: SqlExecutor,
  plantaId: string,
  posicoes: readonly GeneratedPosicao[],
): Promise<void> {
  const keepIds = posicoes.map((p) => p.id);
  if (keepIds.length === 0) {
    await tx.query("DELETE FROM posicoes WHERE planta_id = $1", [plantaId]);
  } else {
    await tx.query(
      "DELETE FROM posicoes WHERE planta_id = $1 AND id <> ALL($2::text[])",
      [plantaId, keepIds],
    );
  }

  for (const pos of posicoes) {
    await tx.query(
      `INSERT INTO posicoes (
         id, planta_id, gondola_id, codigo, corredor, lado, secao_id,
         x, y, parada_x, parada_y
       )
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
       ON CONFLICT (planta_id, id) DO UPDATE SET
         gondola_id = EXCLUDED.gondola_id,
         codigo = EXCLUDED.codigo,
         corredor = EXCLUDED.corredor,
         lado = EXCLUDED.lado,
         secao_id = EXCLUDED.secao_id,
         x = EXCLUDED.x,
         y = EXCLUDED.y,
         parada_x = EXCLUDED.parada_x,
         parada_y = EXCLUDED.parada_y`,
      [
        pos.id,
        plantaId,
        pos.gondola_id,
        pos.codigo,
        pos.corredor,
        pos.lado,
        pos.secao_id,
        pos.ponto.x,
        pos.ponto.y,
        pos.parada.x,
        pos.parada.y,
      ],
    );
  }
}

export class PlantaService {
  constructor(
    private readonly database: DatabaseClient,
    private readonly objectStorage: ObjectStorage,
  ) {}

  async getActivePlanta(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<
    Result<
      {
        planta: PlantaRecord | null;
        versoes: PlantaVersaoSummary[];
        validation: ValidationReport | null;
        retired_anchor_codes: string[];
      },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    const retiredAnchorCodes = await listRetiredAnchorCodes(this.database, lojaId);
    const rowRes = await this.database.query<PlantaRow>(
      `SELECT id, loja_id, nome, andar, ordem, ativa, versao_planta,
              georref_lat, georref_lon, georref_azimute,
              referencia_fundo, rascunho, updated_at, created_at
       FROM plantas
       WHERE loja_id = $1 AND ativa = TRUE
       LIMIT 1`,
      [lojaId],
    );
    const row = rowRes.rows[0];
    if (!row) {
      return ok({
        planta: null,
        versoes: [],
        validation: null,
        retired_anchor_codes: retiredAnchorCodes,
      });
    }

    const planta = toPlantaRecord(row);
    const versoes = await listPlantaVersions(this.database, planta.id);
    const validation = validatePlantaDocument(planta.rascunho);
    return ok({
      planta,
      versoes,
      validation,
      retired_anchor_codes: retiredAnchorCodes,
    });
  }

  async saveDraft(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    input: {
      nome?: string | undefined;
      andar?: number | undefined;
      rascunho: PlantaDocument;
      referencia_fundo?: ReferenciaFundoCalibracao | null | undefined;
      confirmar_remocao_posicoes?: boolean | undefined;
    },
  ): Promise<
    Result<
      {
        planta: PlantaRecord;
        validation: ValidationReport;
        removed_alocacoes_produtos_count: number;
        retired_anchor_codes: string[];
      },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    if (
      input.referencia_fundo?.storage_key !== undefined &&
      !isValidLojaReferenceStorageKey(lojaId, input.referencia_fundo.storage_key)
    ) {
      return err({
        statusCode: 403,
        message: "Fundo de referencia nao pertence a esta Loja",
      });
    }

    const snappedRawDoc = stripReferenceForSnapshot(input.rascunho);

    return this.database.withTransaction(async (tx) => {
      const syncedAnchors = await syncAnchorCodes(tx, lojaId, snappedRawDoc);
      if (!syncedAnchors.success) {
        return syncedAnchors;
      }
      const snappedDoc = syncedAnchors.data;
      const newPosicoes = generatePosicoes(snappedDoc);
      const newPosicaoIds = new Set(newPosicoes.map((p) => p.id));
      const georef = snappedDoc.georreferenciamento ?? null;

      const existingRes = await tx.query<PlantaRow>(
        `SELECT id, loja_id, nome, andar, ordem, ativa, versao_planta,
                georref_lat, georref_lon, georref_azimute,
                referencia_fundo, rascunho, updated_at, created_at
         FROM plantas
         WHERE loja_id = $1 AND ativa = TRUE
         FOR UPDATE`,
        [lojaId],
      );
      const existing = existingRes.rows[0];
      let impactedCount = 0;

      if (existing) {
        const existingPosRes = await tx.query<{ id: string }>(
          "SELECT id FROM posicoes WHERE planta_id = $1",
          [existing.id],
        );
        const removedIds = existingPosRes.rows
          .map((r) => r.id)
          .filter((id) => !newPosicaoIds.has(id));
        impactedCount = await countImpactedProdutos(tx, existing.id, removedIds);

        if (impactedCount > 0 && input.confirmar_remocao_posicoes !== true) {
          return err<PlantaDomainError>({
            statusCode: 409,
            code: "POSICAO_REMOVAL_CONFIRMATION_REQUIRED",
            message: `${impactedCount} Produto(s) perderao localizacao e permanecerao disponiveis sem Alocacao.`,
            impacted_produtos_count: impactedCount,
            removed_posicao_ids: removedIds,
          });
        }
      }

      const nome = input.nome?.trim() || existing?.nome || "Planta Principal";
      const andar = input.andar ?? existing?.andar ?? 0;
      const nextReference =
        input.referencia_fundo === undefined
          ? (existing?.referencia_fundo ?? null)
          : input.referencia_fundo;

      const savedRes = existing
        ? await tx.query<PlantaRow>(
            `UPDATE plantas
             SET nome = $2,
                 andar = $3,
                 georref_lat = $4,
                 georref_lon = $5,
                 georref_azimute = $6,
                 referencia_fundo = $7::jsonb,
                 rascunho = $8::jsonb,
                 updated_at = now()
             WHERE id = $1
             RETURNING id, loja_id, nome, andar, ordem, ativa, versao_planta,
                       georref_lat, georref_lon, georref_azimute,
                       referencia_fundo, rascunho, updated_at, created_at`,
            [
              existing.id,
              nome,
              andar,
              georef?.latitude ?? null,
              georef?.longitude ?? null,
              georef?.azimute ?? null,
              nextReference ? JSON.stringify(nextReference) : null,
              JSON.stringify(snappedDoc),
            ],
          )
        : await tx.query<PlantaRow>(
            `INSERT INTO plantas (
               loja_id, nome, andar, ordem, ativa, versao_planta,
               georref_lat, georref_lon, georref_azimute,
               referencia_fundo, rascunho
             )
             VALUES (
               $1, $2, $3,
               (SELECT COALESCE(MAX(ordem) + 1, 0) FROM plantas WHERE loja_id = $1),
               TRUE, 0, $4, $5, $6, $7::jsonb, $8::jsonb
             )
             RETURNING id, loja_id, nome, andar, ordem, ativa, versao_planta,
                       georref_lat, georref_lon, georref_azimute,
                       referencia_fundo, rascunho, updated_at, created_at`,
            [
              lojaId,
              nome,
              andar,
              georef?.latitude ?? null,
              georef?.longitude ?? null,
              georef?.azimute ?? null,
              nextReference ? JSON.stringify(nextReference) : null,
              JSON.stringify(snappedDoc),
            ],
          );

      const savedRow = firstRowOrThrow(savedRes.rows, "plantas saveDraft");
      await syncPosicoes(tx, savedRow.id, newPosicoes);

      const planta = toPlantaRecord(savedRow);
      const validation = validatePlantaDocument(planta.rascunho);
      const retiredAnchorCodes = await listRetiredAnchorCodes(tx, lojaId);
      return ok({
        planta,
        validation,
        removed_alocacoes_produtos_count: impactedCount,
        retired_anchor_codes: retiredAnchorCodes,
      });
    });
  }

  async checkPosicoesRemovalImpact(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    posicaoIds: readonly string[],
  ): Promise<
    Result<
      { impacted_produtos_count: number; posicao_ids: string[] },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    const plantaRes = await this.database.query<{ id: string }>(
      "SELECT id FROM plantas WHERE loja_id = $1 AND ativa = TRUE LIMIT 1",
      [lojaId],
    );
    const planta = plantaRes.rows[0];
    if (!planta) {
      return ok({ impacted_produtos_count: 0, posicao_ids: [...posicaoIds] });
    }

    const count = await countImpactedProdutos(this.database, planta.id, posicaoIds);
    return ok({ impacted_produtos_count: count, posicao_ids: [...posicaoIds] });
  }

  async uploadReferenceBackground(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    input: {
      file_name: string;
      content_type: string;
      content_base64: string;
    },
  ): Promise<
    Result<
      {
        storage_key: string;
        file_name: string;
        content_type: string;
        size_bytes: number;
      },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    const ext = ALLOWED_REFERENCE_EXT[input.content_type];
    if (!ext) {
      return err({
        statusCode: 400,
        message: "Tipo de arquivo nao suportado para fundo de referencia (use PNG, JPEG ou PDF)",
      });
    }

    const buffer = Buffer.from(input.content_base64, "base64");
    if (buffer.byteLength === 0 || buffer.byteLength > MAX_REFERENCE_BYTES) {
      return err({
        statusCode: 400,
        message: "Arquivo de referencia vazio ou acima do limite de 10 MB",
      });
    }

    const storageKey = `lojas/${lojaId}/referencia-fundo/${randomUUID()}.${ext}`;
    const putResult = await this.objectStorage.putObject(
      storageKey,
      new Uint8Array(buffer),
      input.content_type,
    );
    if (!putResult.success) {
      return err({
        statusCode: 502,
        message: `Falha ao armazenar fundo de referencia: ${putResult.error}`,
      });
    }

    return ok({
      storage_key: storageKey,
      file_name: input.file_name.trim(),
      content_type: input.content_type,
      size_bytes: buffer.byteLength,
    });
  }

  async getReferenceBackground(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<Result<{ body: Uint8Array; contentType: string }, PlantaDomainError>> {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    const plantaRes = await this.database.query<{ referencia_fundo: unknown }>(
      `SELECT referencia_fundo
       FROM plantas
       WHERE loja_id = $1 AND ativa = TRUE
       LIMIT 1`,
      [lojaId],
    );
    const ref = parseReferenceFromJson(plantaRes.rows[0]?.referencia_fundo);
    if (!ref?.storage_key) {
      return err({
        statusCode: 404,
        message: "Fundo de referencia nao configurado para esta Planta",
      });
    }
    if (!isValidLojaReferenceStorageKey(lojaId, ref.storage_key)) {
      return err({
        statusCode: 403,
        message: "Fundo de referencia nao pertence a esta Loja",
      });
    }

    const obj = await this.objectStorage.getObject(ref.storage_key);
    if (!obj.success) {
      return err({
        statusCode: 404,
        message: "Arquivo de fundo de referencia nao encontrado",
      });
    }

    return ok(obj.data);
  }

  async publishPlanta(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<
    Result<
      {
        planta: PlantaRecord;
        versao_publicada: number;
        versoes: PlantaVersaoSummary[];
        validation: ValidationReport;
        retired_anchor_codes: string[];
      },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    return this.database.withTransaction(async (tx) => {
      const existingRes = await tx.query<PlantaRow>(
        `SELECT id, loja_id, nome, andar, ordem, ativa, versao_planta,
                georref_lat, georref_lon, georref_azimute,
                referencia_fundo, rascunho, updated_at, created_at
         FROM plantas
         WHERE loja_id = $1 AND ativa = TRUE
         FOR UPDATE`,
        [lojaId],
      );
      const existing = existingRes.rows[0];
      if (!existing) {
        return err<PlantaDomainError>({
          statusCode: 404,
          message: "Nenhuma Planta em rascunho cadastrada para esta Loja",
        });
      }

      const current = toPlantaRecord(existing);
      const snapshot = stripReferenceForSnapshot(current.rascunho);
      const validation = validatePlantaDocument(snapshot);
      if (!validation.can_publish) {
        return err<PlantaDomainError>({
          statusCode: 422,
          code: "PLANTA_VALIDATION_FAILED",
          message: "Corrija os bloqueios topologicos antes de publicar a Planta.",
          validation,
        });
      }

      const updatedRes = await tx.query<PlantaRow>(
        `UPDATE plantas
         SET versao_planta = versao_planta + 1,
             rascunho = $2::jsonb,
             updated_at = now()
         WHERE id = $1
         RETURNING id, loja_id, nome, andar, ordem, ativa, versao_planta,
                   georref_lat, georref_lon, georref_azimute,
                   referencia_fundo, rascunho, updated_at, created_at`,
        [existing.id, JSON.stringify(snapshot)],
      );
      const updated = firstRowOrThrow(updatedRes.rows, "plantas publish");
      const georef = rowToGeoref(updated) ?? snapshot.georreferenciamento ?? null;

      await tx.query(
        `INSERT INTO planta_versoes (
           planta_id, versao_planta, snapshot,
           georref_lat, georref_lon, georref_azimute, publicada_por
         )
         VALUES ($1, $2, $3::jsonb, $4, $5, $6, $7)`,
        [
          updated.id,
          updated.versao_planta,
          JSON.stringify(snapshot),
          georef?.latitude ?? null,
          georef?.longitude ?? null,
          georef?.azimute ?? null,
          principal.id,
        ],
      );

      await pruneOldVersions(tx, updated.id);
      await syncPosicoes(tx, updated.id, generatePosicoes(snapshot));

      const versoes = await listPlantaVersions(tx, updated.id);
      const retiredAnchorCodes = await listRetiredAnchorCodes(tx, lojaId);
      return ok({
        planta: toPlantaRecord(updated),
        versao_publicada: updated.versao_planta,
        versoes,
        validation,
        retired_anchor_codes: retiredAnchorCodes,
      });
    });
  }

  async listVersions(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<Result<{ versoes: PlantaVersaoSummary[] }, PlantaDomainError>> {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    const plantaRes = await this.database.query<{ id: string }>(
      "SELECT id FROM plantas WHERE loja_id = $1 AND ativa = TRUE LIMIT 1",
      [lojaId],
    );
    const planta = plantaRes.rows[0];
    if (!planta) {
      return ok({ versoes: [] });
    }

    return ok({ versoes: await listPlantaVersions(this.database, planta.id) });
  }

  async rollbackToVersion(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    targetVersao: number,
  ): Promise<
    Result<
      {
        planta: PlantaRecord;
        versao_restaurada_de: number;
        versoes: PlantaVersaoSummary[];
        validation: ValidationReport;
      },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    return this.database.withTransaction(async (tx) => {
      const existingRes = await tx.query<PlantaRow>(
        `SELECT id, loja_id, nome, andar, ordem, ativa, versao_planta,
                georref_lat, georref_lon, georref_azimute,
                referencia_fundo, rascunho, updated_at, created_at
         FROM plantas
         WHERE loja_id = $1 AND ativa = TRUE
         FOR UPDATE`,
        [lojaId],
      );
      const existing = existingRes.rows[0];
      if (!existing) {
        return err<PlantaDomainError>({
          statusCode: 404,
          message: "Planta nao encontrada para esta Loja",
        });
      }

      const targetRes = await tx.query<PlantaSnapshotRow>(
        `SELECT versao_planta, snapshot, georref_lat, georref_lon, georref_azimute
         FROM planta_versoes
         WHERE planta_id = $1 AND versao_planta = $2`,
        [existing.id, targetVersao],
      );
      const target = targetRes.rows[0];
      if (!target) {
        return err<PlantaDomainError>({
          statusCode: 404,
          message: "Versao de Planta nao encontrada ou ja removida do historico recente",
        });
      }

      const rawRestoredDoc = stripReferenceForSnapshot(
        parseDocumentFromJson(target.snapshot),
      );
      const retiredAnchorCodes = await listRetiredAnchorCodes(tx, lojaId);
      const retiredSet = new Set(
        retiredAnchorCodes.map((c) => c.trim().toUpperCase()),
      );
      const restoredDoc: PlantaDocument = {
        ...rawRestoredDoc,
        blocks: rawRestoredDoc.blocks.map((block) =>
          block.type === "anchor" &&
          retiredSet.has(block.codigo.trim().toUpperCase())
            ? { ...block, ativa: false }
            : block,
        ),
      };
      const georef = rowToGeoref(target) ?? restoredDoc.georreferenciamento ?? null;

      const updatedRes = await tx.query<PlantaRow>(
        `UPDATE plantas
         SET versao_planta = versao_planta + 1,
             rascunho = $2::jsonb,
             georref_lat = $3,
             georref_lon = $4,
             georref_azimute = $5,
             updated_at = now()
         WHERE id = $1
         RETURNING id, loja_id, nome, andar, ordem, ativa, versao_planta,
                   georref_lat, georref_lon, georref_azimute,
                   referencia_fundo, rascunho, updated_at, created_at`,
        [
          existing.id,
          JSON.stringify(restoredDoc),
          georef?.latitude ?? null,
          georef?.longitude ?? null,
          georef?.azimute ?? null,
        ],
      );
      const updated = firstRowOrThrow(updatedRes.rows, "plantas rollback");

      await tx.query(
        `INSERT INTO planta_versoes (
           planta_id, versao_planta, snapshot,
           georref_lat, georref_lon, georref_azimute, publicada_por
         )
         VALUES ($1, $2, $3::jsonb, $4, $5, $6, $7)`,
        [
          updated.id,
          updated.versao_planta,
          JSON.stringify(restoredDoc),
          georef?.latitude ?? null,
          georef?.longitude ?? null,
          georef?.azimute ?? null,
          principal.id,
        ],
      );

      await pruneOldVersions(tx, updated.id);
      await syncPosicoes(tx, updated.id, generatePosicoes(restoredDoc));

      const planta = toPlantaRecord(updated);
      const versoes = await listPlantaVersions(tx, updated.id);
      const validation = validatePlantaDocument(planta.rascunho);

      return ok({
        planta,
        versao_restaurada_de: target.versao_planta,
        versoes,
        validation,
        retired_anchor_codes: retiredAnchorCodes,
      });
    });
  }

  async deactivateAnchor(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    anchorId: string,
  ): Promise<
    Result<
      {
        planta: PlantaRecord;
        validation: ValidationReport;
        retired_anchor_codes: string[];
      },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    return this.database.withTransaction(async (tx) => {
      const existingRes = await tx.query<PlantaRow>(
        `SELECT id, loja_id, nome, andar, ordem, ativa, versao_planta,
                georref_lat, georref_lon, georref_azimute,
                referencia_fundo, rascunho, updated_at, created_at
         FROM plantas
         WHERE loja_id = $1 AND ativa = TRUE
         FOR UPDATE`,
        [lojaId],
      );
      const existing = existingRes.rows[0];
      if (!existing) {
        return err<PlantaDomainError>({
          statusCode: 404,
          message: "Nenhuma Planta ativa encontrada para esta Loja",
        });
      }

      const current = toPlantaRecord(existing);
      const foundAnchor = current.rascunho.blocks.find(
        (block): block is AnchorBlock =>
          block.type === "anchor" && block.id === anchorId,
      );
      if (!foundAnchor) {
        return err<PlantaDomainError>({
          statusCode: 404,
          message: "Ancora nao encontrada na Planta desta Loja",
        });
      }

      const updatedBlocks = current.rascunho.blocks.map((block) =>
        block.type === "anchor" && block.id === anchorId
          ? { ...block, ativa: false }
          : block,
      );

      const normCode = foundAnchor.codigo.trim().toUpperCase();
      const family: AprilTagFamilyName = foundAnchor.familia ?? "tagStandard41h12";
      let resolvedTagId = foundAnchor.tag_id;
      if (resolvedTagId === undefined) {
        const nextIdRes = await tx.query<{ next_id: number }>(
          `SELECT COALESCE(MAX(tag_id) + 1, 1) AS next_id
           FROM loja_ancora_codigos
           WHERE loja_id = $1 AND tag_family = $2`,
          [lojaId, family],
        );
        resolvedTagId = nextIdRes.rows[0]?.next_id ?? 1;
      }

      await tx.query(
        `INSERT INTO loja_ancora_codigos (
           loja_id, anchor_block_id, codigo, tag_family, tag_id, ativa, desativada_em
         )
         VALUES ($1, $2, $3, $4, $5, FALSE, now())
         ON CONFLICT (loja_id, codigo) DO UPDATE SET
           ativa = FALSE,
           desativada_em = COALESCE(loja_ancora_codigos.desativada_em, now())`,
        [lojaId, foundAnchor.id, normCode, family, resolvedTagId],
      );

      const nextDoc: PlantaDocument = {
        ...current.rascunho,
        blocks: updatedBlocks,
      };
      const savedRes = await tx.query<PlantaRow>(
        `UPDATE plantas
         SET rascunho = $2::jsonb,
             updated_at = now()
         WHERE id = $1
         RETURNING id, loja_id, nome, andar, ordem, ativa, versao_planta,
                   georref_lat, georref_lon, georref_azimute,
                   referencia_fundo, rascunho, updated_at, created_at`,
        [existing.id, JSON.stringify(nextDoc)],
      );
      const savedRow = firstRowOrThrow(savedRes.rows, "deactivateAnchor");
      const planta = toPlantaRecord(savedRow);
      const validation = validatePlantaDocument(planta.rascunho);
      const retiredCodes = await listRetiredAnchorCodes(tx, lojaId);
      return ok({
        planta,
        validation,
        retired_anchor_codes: retiredCodes,
      });
    });
  }

  async generateAnchorsPdfForLoja(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    anchorIdsFilter?: readonly string[],
  ): Promise<Result<Uint8Array, PlantaDomainError>> {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    const metaRes = await this.database.query<{
      loja_codigo: string;
      loja_nome: string;
      rede_nome: string;
    }>(
      `SELECT l.codigo AS loja_codigo, l.nome AS loja_nome, r.nome AS rede_nome
       FROM lojas l
       INNER JOIN redes r ON r.id = l.rede_id
       WHERE l.id = $1
       LIMIT 1`,
      [lojaId],
    );
    const meta = metaRes.rows[0];
    if (!meta) {
      return err({ statusCode: 404, message: "Loja nao encontrada" });
    }

    const plantaRes = await this.database.query<PlantaRow>(
      `SELECT id, loja_id, nome, andar, ordem, ativa, versao_planta,
              georref_lat, georref_lon, georref_azimute,
              referencia_fundo, rascunho, updated_at, created_at
       FROM plantas
       WHERE loja_id = $1 AND ativa = TRUE
       LIMIT 1`,
      [lojaId],
    );
    const row = plantaRes.rows[0];
    if (!row) {
      return err({
        statusCode: 404,
        message: "Nenhuma Planta ativa encontrada para gerar PDF de Ancoras",
      });
    }

    const record = toPlantaRecord(row);
    const filterSet =
      anchorIdsFilter && anchorIdsFilter.length > 0
        ? new Set(anchorIdsFilter)
        : null;

    const printable: PrintableAnchorItem[] = [];
    let fallbackSeq = 1;
    for (const block of record.rascunho.blocks) {
      if (block.type !== "anchor" || !block.ativa) continue;
      if (filterSet && !filterSet.has(block.id)) continue;
      printable.push({
        id: block.id,
        codigo: block.codigo,
        tamanho_cm: block.tamanho_cm ?? 14,
        familia: block.familia ?? "tagStandard41h12",
        tag_id: block.tag_id ?? fallbackSeq,
      });
      fallbackSeq++;
    }

    if (printable.length === 0) {
      return err({
        statusCode: 400,
        message: "Nenhuma Ancora ativa encontrada para impressao em PDF",
      });
    }

    const pdfBytes = await generateAnchorsPdf({
      redeNome: meta.rede_nome,
      lojaCodigo: meta.loja_codigo,
      lojaNome: meta.loja_nome,
      anchors: printable,
    });
    return ok(pdfBytes);
  }

  async generateEntryPosterPdfForLoja(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<Result<Uint8Array, PlantaDomainError>> {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

    const metaRes = await this.database.query<{
      loja_codigo: string;
      loja_nome: string;
      rede_nome: string;
      rede_slug: string;
    }>(
      `SELECT l.codigo AS loja_codigo, l.nome AS loja_nome,
              r.nome AS rede_nome, r.slug AS rede_slug
       FROM lojas l
       INNER JOIN redes r ON r.id = l.rede_id
       WHERE l.id = $1
       LIMIT 1`,
      [lojaId],
    );
    const meta = metaRes.rows[0];
    if (!meta) {
      return err({ statusCode: 404, message: "Loja nao encontrada" });
    }

    const qrPayload = `wayfinder://loja/${lojaId}?rede=${encodeURIComponent(meta.rede_slug)}&codigo=${encodeURIComponent(meta.loja_codigo)}`;
    const pdfBytes = await generateEntryPosterPdf({
      redeNome: meta.rede_nome,
      lojaCodigo: meta.loja_codigo,
      lojaNome: meta.loja_nome,
      qrPayload,
    });
    return ok(pdfBytes);
  }
}
