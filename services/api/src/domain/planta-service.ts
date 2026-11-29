import { randomUUID } from "node:crypto";
import * as v from "valibot";
import {
  firstRowOrThrow,
  type DatabaseClient,
  type SqlExecutor,
} from "../infra/database.js";
import type { ObjectStorage } from "../infra/object-storage.js";
import { err, ok, type Result } from "../types/result.js";
import { authorizeLojaAccess } from "./loja-access.js";
import {
  generatePosicoes,
  PlantaDocumentSchema,
  ReferenciaFundoSchema,
  snapPlantaDocument,
  validatePlantaDocument,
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
      },
      PlantaDomainError
    >
  > {
    const access = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!access.success) {
      return access;
    }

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
      return ok({ planta: null, versoes: [], validation: null });
    }

    const planta = toPlantaRecord(row);
    const versoes = await listPlantaVersions(this.database, planta.id);
    const validation = validatePlantaDocument(planta.rascunho);
    return ok({ planta, versoes, validation });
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

    const snappedDoc = stripReferenceForSnapshot(input.rascunho);
    const newPosicoes = generatePosicoes(snappedDoc);
    const newPosicaoIds = new Set(newPosicoes.map((p) => p.id));
    const georef = snappedDoc.georreferenciamento ?? null;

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
      return ok({
        planta,
        validation,
        removed_alocacoes_produtos_count: impactedCount,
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
      return ok({
        planta: toPlantaRecord(updated),
        versao_publicada: updated.versao_planta,
        versoes,
        validation,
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

      const restoredDoc = stripReferenceForSnapshot(
        parseDocumentFromJson(target.snapshot),
      );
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
      });
    });
  }
}
