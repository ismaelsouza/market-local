import * as v from "valibot";
import {
  firstRowOrThrow,
  type DatabaseClient,
  type SqlExecutor,
} from "../infra/database.js";
import { err, ok, type Result } from "../types/result.js";
import {
  buildProdutoSearchCondition,
  EAN_REGEX,
  loadEansByProdutoIds,
  normalizeOptionalText,
  type CsvValidationError,
} from "./catalogo-shared.js";
import { parseCsvDocument, type ParsedCsvRow } from "./csv-parser.js";
import { authorizeLojaAccess } from "./loja-access.js";
import type { AuthenticatedPrincipal } from "./roles.js";

const MAX_KEPT_CATALOGO_VERSIONS = 5;

const CatalogoSnapshotSchema = v.object({
  produtos: v.array(
    v.object({
      produto_id: v.pipe(v.string(), v.uuid()),
      disponivel: v.boolean(),
    }),
  ),
  alocacoes: v.array(
    v.object({
      produto_id: v.pipe(v.string(), v.uuid()),
      posicao_id: v.pipe(v.string(), v.minLength(1)),
      tipo: v.picklist(["principal", "secundaria"]),
      dica: v.nullable(v.string()),
    }),
  ),
});

type CatalogoSnapshot = v.InferOutput<typeof CatalogoSnapshotSchema>;

export type AlocacaoTipo = "principal" | "secundaria";

export interface AlocacoesDomainError {
  readonly statusCode: 400 | 403 | 404 | 409 | 422;
  readonly message: string;
  readonly code?: string;
  readonly errors?: CsvValidationError[];
}

export interface PosicaoResumoRecord {
  readonly id: string;
  readonly codigo: string;
  readonly corredor: string;
  readonly lado: string;
  readonly secao_id: string | null;
}

export interface AlocacaoRecord {
  readonly id: string;
  readonly planta_id: string;
  readonly posicao_id: string;
  readonly posicao_codigo: string;
  readonly corredor: string;
  readonly lado: string;
  readonly produto_id: string;
  readonly tipo: AlocacaoTipo;
  readonly dica: string | null;
  readonly updated_at: string;
}

export interface LojaProdutoCatalogoRecord {
  readonly id: string;
  readonly rede_id: string;
  readonly codigo_interno: string;
  readonly nome: string;
  readonly marca: string | null;
  readonly categoria: string | null;
  readonly sinonimos: string[];
  readonly eans: string[];
  readonly foto_url: string | null;
  readonly miniatura_url: string | null;
  readonly disponivel_na_loja: boolean;
  readonly alocacoes: AlocacaoRecord[];
}

export interface CatalogoVersaoSummaryRecord {
  readonly id: string;
  readonly loja_id: string;
  readonly versao_catalogo: number;
  readonly publicada_por: string | null;
  readonly publicada_em: string;
}

export interface LojaCatalogoWorkspace {
  readonly loja_id: string;
  readonly versao_catalogo: number;
  readonly versao_planta: number;
  readonly posicoes: PosicaoResumoRecord[];
  readonly produtos: LojaProdutoCatalogoRecord[];
  readonly versoes: CatalogoVersaoSummaryRecord[];
  readonly versao_restaurada_de?: number;
}

export interface EanLookupResult {
  readonly loja_id: string;
  readonly versao_catalogo: number;
  readonly produto: LojaProdutoCatalogoRecord;
  readonly disponivel_na_loja: boolean;
  readonly alocacoes: AlocacaoRecord[];
}

export interface UpsertAlocacaoResult {
  readonly alocacao: AlocacaoRecord;
  readonly versao_catalogo: number;
  readonly versao_planta: number;
  readonly versoes: CatalogoVersaoSummaryRecord[];
}

export interface DeleteAlocacaoResult {
  readonly deleted_id: string;
  readonly versao_catalogo: number;
  readonly versao_planta: number;
  readonly versoes: CatalogoVersaoSummaryRecord[];
}

export interface SetDisponibilidadeResult {
  readonly loja_id: string;
  readonly produto_id: string;
  readonly disponivel_na_loja: boolean;
  readonly versao_catalogo: number;
  readonly versao_planta: number;
  readonly versoes: CatalogoVersaoSummaryRecord[];
}

export interface AlocacaoCsvPreviewRow {
  readonly line: number;
  readonly codigo_interno: string;
  readonly disponivel: boolean;
  readonly posicao_codigo: string | null;
  readonly tipo: AlocacaoTipo | null;
  readonly dica: string | null;
}

export interface AlocacaoCsvPreviewResult {
  readonly total_rows: number;
  readonly valid_count: number;
  readonly error_count: number;
  readonly errors: CsvValidationError[];
  readonly preview_rows: AlocacaoCsvPreviewRow[];
}

export interface AlocacaoCsvConfirmResult {
  readonly imported_count: number;
  readonly versao_catalogo: number;
  readonly versao_planta: number;
  readonly versoes: CatalogoVersaoSummaryRecord[];
}

export interface AlocacaoCsvTemplatePayload {
  readonly fileName: string;
  readonly contentType: string;
  readonly content: string;
}

interface ActivePlantaInfo {
  id: string;
  versao_planta: number;
}

interface LojaProdutoSqlRow {
  id: string;
  rede_id: string;
  codigo_interno: string;
  nome: string;
  marca: string | null;
  categoria: string | null;
  sinonimos: string[] | null;
  foto_url: string | null;
  miniatura_url: string | null;
  disponivel_na_loja: boolean;
}

interface AlocacaoSqlRow {
  id: string;
  planta_id: string;
  posicao_id: string;
  posicao_codigo: string;
  corredor: string;
  lado: string;
  produto_id: string;
  tipo: string;
  dica: string | null;
  updated_at: Date;
}

interface VersaoSqlRow {
  id: string;
  loja_id: string;
  versao_catalogo: number;
  publicada_por: string | null;
  publicada_em: Date;
}

interface CsvLookupMaps {
  readonly produtoIdByCodigo: Map<string, string>;
  readonly activePlanta: ActivePlantaInfo | null;
  readonly posicaoIdByCodigo: Map<string, string>;
}

interface ResolvedCsvRow {
  readonly produtoId: string;
  readonly disponivel: boolean;
  readonly plantaId: string | null;
  readonly posicaoId: string | null;
  readonly tipo: AlocacaoTipo | null;
  readonly dica: string | null;
}

function parseCsvBoolean(raw: string): boolean | null {
  const clean = raw.trim().toLowerCase();
  if (clean === "true" || clean === "1" || clean === "sim" || clean === "s") {
    return true;
  }
  if (
    clean === "false" ||
    clean === "0" ||
    clean === "nao" ||
    clean === "não" ||
    clean === "n"
  ) {
    return false;
  }
  return null;
}

function toAlocacaoTipo(raw: string): AlocacaoTipo {
  return raw === "secundaria" ? "secundaria" : "principal";
}

function buildAlocacaoRecord(params: {
  id: string;
  plantaId: string;
  posicaoId: string;
  posicaoCodigo: string;
  corredor: string;
  lado: string;
  produtoId: string;
  tipo: AlocacaoTipo;
  dica: string | null;
  updatedAt: Date;
}): AlocacaoRecord {
  return {
    id: params.id,
    planta_id: params.plantaId,
    posicao_id: params.posicaoId,
    posicao_codigo: params.posicaoCodigo,
    corredor: params.corredor,
    lado: params.lado,
    produto_id: params.produtoId,
    tipo: params.tipo,
    dica: params.dica,
    updated_at: params.updatedAt.toISOString(),
  };
}

function mapAlocacaoRow(row: AlocacaoSqlRow): AlocacaoRecord {
  return buildAlocacaoRecord({
    id: row.id,
    plantaId: row.planta_id,
    posicaoId: row.posicao_id,
    posicaoCodigo: row.posicao_codigo,
    corredor: row.corredor,
    lado: row.lado,
    produtoId: row.produto_id,
    tipo: toAlocacaoTipo(row.tipo),
    dica: row.dica,
    updatedAt: row.updated_at,
  });
}

function mapVersaoRow(row: VersaoSqlRow): CatalogoVersaoSummaryRecord {
  return {
    id: row.id,
    loja_id: row.loja_id,
    versao_catalogo: row.versao_catalogo,
    publicada_por: row.publicada_por,
    publicada_em: row.publicada_em.toISOString(),
  };
}

function validateOptionalAlocacaoFields(
  posCodigo: string,
  rawTipo: string,
  lookup: CsvLookupMaps,
): {
  posicaoId: string | null;
  tipo: AlocacaoTipo | null;
  reasons: string[];
} {
  if (posCodigo.length === 0) {
    return { posicaoId: null, tipo: null, reasons: [] };
  }

  const reasons: string[] = [];
  let posicaoId: string | null = null;
  if (!lookup.activePlanta) {
    reasons.push("Loja sem Planta ativa para alocar Produto em Posicao");
  } else {
    posicaoId = lookup.posicaoIdByCodigo.get(posCodigo) ?? null;
    if (!posicaoId) {
      reasons.push(
        `Posicao '${posCodigo}' nao existe na Planta ativa desta Loja`,
      );
    }
  }

  const effectiveTipo = rawTipo.length === 0 ? "principal" : rawTipo;
  let tipo: AlocacaoTipo | null = null;
  if (effectiveTipo !== "principal" && effectiveTipo !== "secundaria") {
    reasons.push(
      `Tipo de Alocacao '${rawTipo}' invalido (use principal ou secundaria)`,
    );
  } else {
    tipo = effectiveTipo;
  }

  return { posicaoId, tipo, reasons };
}

function validateCsvRow(
  row: ParsedCsvRow,
  headerIndex: ReadonlyMap<string, number>,
  lookup: CsvLookupMaps,
  seenPairs: Set<string>,
):
  | { ok: true; previewRow: AlocacaoCsvPreviewRow; resolvedRow: ResolvedCsvRow }
  | { ok: false; error: CsvValidationError } {
  const readCell = (col: string): string => {
    const idx = headerIndex.get(col);
    if (idx === undefined) return "";
    return (row.values[idx] ?? "").trim();
  };

  const reasons: string[] = [];
  const codigo = readCell("codigo_interno");
  const rawDisponivel = readCell("disponivel");
  const posCodigo = readCell("posicao_codigo");
  const rawTipo = readCell("tipo").toLowerCase();
  const dica = normalizeOptionalText(readCell("dica"));

  let produtoId: string | undefined;
  if (codigo.length === 0) {
    reasons.push("codigo_interno obrigatorio");
  } else {
    produtoId = lookup.produtoIdByCodigo.get(codigo);
    if (!produtoId) {
      reasons.push(`Produto '${codigo}' nao existe no catalogo da Rede`);
    }
  }

  const disponivel =
    rawDisponivel.length === 0 ? true : parseCsvBoolean(rawDisponivel);
  if (disponivel === null) {
    reasons.push(
      `Valor invalido para disponivel: '${rawDisponivel}' (use true ou false)`,
    );
  }

  const alocCheck = validateOptionalAlocacaoFields(posCodigo, rawTipo, lookup);
  reasons.push(...alocCheck.reasons);

  const pairKey = `${codigo}::${posCodigo}`;
  if (codigo.length > 0 && seenPairs.has(pairKey)) {
    reasons.push(
      posCodigo.length > 0
        ? `Linha duplicada para '${codigo}' na Posicao '${posCodigo}'`
        : `Linha duplicada para '${codigo}'`,
    );
  } else if (codigo.length > 0) {
    seenPairs.add(pairKey);
  }

  if (reasons.length > 0 || !produtoId || disponivel === null) {
    return {
      ok: false,
      error: { line: row.line, reason: reasons.join("; ") },
    };
  }

  return {
    ok: true,
    previewRow: {
      line: row.line,
      codigo_interno: codigo,
      disponivel,
      posicao_codigo: posCodigo.length > 0 ? posCodigo : null,
      tipo: alocCheck.tipo,
      dica,
    },
    resolvedRow: {
      produtoId,
      disponivel,
      plantaId: lookup.activePlanta?.id ?? null,
      posicaoId: alocCheck.posicaoId,
      tipo: alocCheck.tipo,
      dica,
    },
  };
}

export class AlocacoesService {
  constructor(private readonly database: DatabaseClient) {}

  async getLojaCatalogo(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    query?: string,
  ): Promise<Result<LojaCatalogoWorkspace, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }
    const workspace = await this.buildWorkspace(
      this.database,
      lojaId,
      auth.data.rede_id,
      query,
    );
    return ok(workspace);
  }

  async findProdutoByEan(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    ean: string,
  ): Promise<Result<EanLookupResult, AlocacoesDomainError>> {
    const cleanEan = ean.trim();
    if (!EAN_REGEX.test(cleanEan)) {
      return err({
        statusCode: 400,
        message: "Codigo de barras EAN invalido (use 8 a 14 digitos).",
      });
    }

    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const activePlanta = await this.loadActivePlanta(this.database, lojaId);
    const [versaoRes, produtos] = await Promise.all([
      this.database.query<{ versao_catalogo: number }>(
        `SELECT versao_catalogo FROM lojas WHERE id = $1`,
        [lojaId],
      ),
      this.loadLojaProdutos(
        this.database,
        lojaId,
        auth.data.rede_id,
        activePlanta?.id ?? null,
        { ean: cleanEan },
      ),
    ]);

    const produto = produtos[0];
    if (!produto) {
      return err({
        statusCode: 404,
        message: `Nenhum Produto encontrado com EAN '${cleanEan}' nesta Rede.`,
      });
    }

    return ok({
      loja_id: lojaId,
      versao_catalogo: versaoRes.rows[0]?.versao_catalogo ?? 0,
      produto,
      disponivel_na_loja: produto.disponivel_na_loja,
      alocacoes: produto.alocacoes,
    });
  }

  async setDisponibilidade(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    produtoId: string,
    disponivel: boolean,
  ): Promise<Result<SetDisponibilidadeResult, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const outcome = await this.database.withTransaction<
      Result<SetDisponibilidadeResult, AlocacoesDomainError>
    >(async (tx) => {
      const produtoCheck = await tx.query<{ id: string }>(
        `SELECT id FROM produtos WHERE id = $1 AND rede_id = $2`,
        [produtoId, auth.data.rede_id],
      );
      if (!produtoCheck.rows[0]) {
        return err({
          statusCode: 404,
          message: "Produto nao encontrado nesta Rede.",
        });
      }

      await tx.query(
        `INSERT INTO loja_produtos (loja_id, produto_id, disponivel, updated_at)
         VALUES ($1, $2, $3, now())
         ON CONFLICT (loja_id, produto_id)
         DO UPDATE SET disponivel = EXCLUDED.disponivel, updated_at = now()`,
        [lojaId, produtoId, disponivel],
      );
      const snapshotInfo = await this.commitCatalogoSnapshot(
        tx,
        lojaId,
        principal.id,
      );
      return ok({
        loja_id: lojaId,
        produto_id: produtoId,
        disponivel_na_loja: disponivel,
        versao_catalogo: snapshotInfo.versao_catalogo,
        versao_planta: snapshotInfo.versao_planta,
        versoes: snapshotInfo.versoes,
      });
    });

    return outcome;
  }

  async upsertAlocacao(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    input: {
      produto_id: string;
      posicao_id: string;
      tipo: AlocacaoTipo;
      dica?: string | null | undefined;
    },
  ): Promise<Result<UpsertAlocacaoResult, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const cleanDica = normalizeOptionalText(input.dica);
    return this.database.withTransaction<
      Result<UpsertAlocacaoResult, AlocacoesDomainError>
    >(async (tx) => {
      const prodCheck = await tx.query<{ id: string }>(
        `SELECT id FROM produtos WHERE id = $1 AND rede_id = $2`,
        [input.produto_id, auth.data.rede_id],
      );
      if (!prodCheck.rows[0]) {
        return err({
          statusCode: 404,
          message: "Produto nao encontrado nesta Rede.",
        });
      }

      const activePlanta = await this.loadActivePlanta(tx, lojaId);
      if (!activePlanta) {
        return err({
          statusCode: 422,
          message: "Loja ainda nao possui Planta com Posicoes salvas.",
        });
      }

      const posCheck = await tx.query<PosicaoResumoRecord>(
        `SELECT id, codigo, corredor, lado, secao_id
           FROM posicoes
          WHERE planta_id = $1 AND id = $2`,
        [activePlanta.id, input.posicao_id],
      );
      const posicao = posCheck.rows[0];
      if (!posicao) {
        return err({
          statusCode: 404,
          message: "Posicao nao encontrada na Planta ativa desta Loja.",
        });
      }

      const inserted = await tx.query<{ id: string; updated_at: Date }>(
        `INSERT INTO alocacoes (planta_id, posicao_id, produto_id, tipo, dica, updated_at)
         VALUES ($1, $2, $3, $4, $5, now())
         ON CONFLICT (produto_id, planta_id, posicao_id)
         DO UPDATE SET tipo = EXCLUDED.tipo, dica = EXCLUDED.dica, updated_at = now()
         RETURNING id, updated_at`,
        [activePlanta.id, posicao.id, input.produto_id, input.tipo, cleanDica],
      );
      const row = firstRowOrThrow(inserted.rows, "Falha ao gravar Alocacao.");
      const snapshotInfo = await this.commitCatalogoSnapshot(
        tx,
        lojaId,
        principal.id,
      );

      return ok({
        alocacao: buildAlocacaoRecord({
          id: row.id,
          plantaId: activePlanta.id,
          posicaoId: posicao.id,
          posicaoCodigo: posicao.codigo,
          corredor: posicao.corredor,
          lado: posicao.lado,
          produtoId: input.produto_id,
          tipo: input.tipo,
          dica: cleanDica,
          updatedAt: row.updated_at,
        }),
        versao_catalogo: snapshotInfo.versao_catalogo,
        versao_planta: snapshotInfo.versao_planta,
        versoes: snapshotInfo.versoes,
      });
    });
  }

  async updateAlocacao(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    alocacaoId: string,
    input: { tipo: AlocacaoTipo; dica?: string | null | undefined },
  ): Promise<Result<UpsertAlocacaoResult, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const cleanDica = normalizeOptionalText(input.dica);
    return this.database.withTransaction<
      Result<UpsertAlocacaoResult, AlocacoesDomainError>
    >(async (tx) => {
      const res = await tx.query<{
        id: string;
        planta_id: string;
        posicao_id: string;
        produto_id: string;
        updated_at: Date;
      }>(
        `UPDATE alocacoes a
            SET tipo = $3,
                dica = $4,
                updated_at = now()
           FROM plantas pl
          WHERE a.id = $1
            AND a.planta_id = pl.id
            AND pl.loja_id = $2
            AND pl.ativa = TRUE
          RETURNING a.id, a.planta_id, a.posicao_id, a.produto_id, a.updated_at`,
        [alocacaoId, lojaId, input.tipo, cleanDica],
      );
      const row = res.rows[0];
      if (!row) {
        return err({
          statusCode: 404,
          message: "Alocacao nao encontrada na Planta ativa desta Loja.",
        });
      }

      const posRes = await tx.query<PosicaoResumoRecord>(
        `SELECT id, codigo, corredor, lado, secao_id
           FROM posicoes
          WHERE planta_id = $1 AND id = $2`,
        [row.planta_id, row.posicao_id],
      );
      const pos = posRes.rows[0];
      const snapshotInfo = await this.commitCatalogoSnapshot(
        tx,
        lojaId,
        principal.id,
      );

      return ok({
        alocacao: buildAlocacaoRecord({
          id: row.id,
          plantaId: row.planta_id,
          posicaoId: row.posicao_id,
          posicaoCodigo: pos?.codigo ?? row.posicao_id,
          corredor: pos?.corredor ?? "",
          lado: pos?.lado ?? "",
          produtoId: row.produto_id,
          tipo: input.tipo,
          dica: cleanDica,
          updatedAt: row.updated_at,
        }),
        versao_catalogo: snapshotInfo.versao_catalogo,
        versao_planta: snapshotInfo.versao_planta,
        versoes: snapshotInfo.versoes,
      });
    });
  }

  async deleteAlocacao(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    alocacaoId: string,
  ): Promise<Result<DeleteAlocacaoResult, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    return this.database.withTransaction<
      Result<DeleteAlocacaoResult, AlocacoesDomainError>
    >(async (tx) => {
      const res = await tx.query<{ id: string }>(
        `DELETE FROM alocacoes a
          USING plantas pl
          WHERE a.id = $1
            AND a.planta_id = pl.id
            AND pl.loja_id = $2
          RETURNING a.id`,
        [alocacaoId, lojaId],
      );
      if (!res.rows[0]) {
        return err({
          statusCode: 404,
          message: "Alocacao nao encontrada nesta Loja.",
        });
      }
      const snapshotInfo = await this.commitCatalogoSnapshot(
        tx,
        lojaId,
        principal.id,
      );
      return ok({
        deleted_id: alocacaoId,
        versao_catalogo: snapshotInfo.versao_catalogo,
        versao_planta: snapshotInfo.versao_planta,
        versoes: snapshotInfo.versoes,
      });
    });
  }

  async getCsvTemplate(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<Result<AlocacaoCsvTemplatePayload, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const content = [
      "codigo_interno,disponivel,posicao_codigo,tipo,dica",
      "COD-001,true,C01-E01,principal,altura dos olhos",
      "COD-001,true,C01-D02,secundaria,ponta do corredor",
    ].join("\n");

    return ok({
      fileName: `modelo-alocacoes-${auth.data.codigo}.csv`,
      contentType: "text/csv; charset=utf-8",
      content,
    });
  }

  async previewCsv(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    csvContent: string,
  ): Promise<Result<AlocacaoCsvPreviewResult, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const validation = await this.validateCsvRows(
      auth.data.rede_id,
      lojaId,
      csvContent,
    );
    return ok(validation.preview);
  }

  async confirmCsv(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    csvContent: string,
  ): Promise<Result<AlocacaoCsvConfirmResult, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const validation = await this.validateCsvRows(
      auth.data.rede_id,
      lojaId,
      csvContent,
    );
    if (validation.preview.error_count > 0) {
      return err({
        statusCode: 422,
        code: "ALOCACAO_CSV_VALIDATION_FAILED",
        message: "Corrija os erros da planilha antes de confirmar a importacao.",
        errors: validation.preview.errors,
      });
    }
    if (validation.preview.preview_rows.length === 0) {
      return err({
        statusCode: 422,
        code: "ALOCACAO_CSV_EMPTY",
        message: "Planilha CSV nao contem linhas para importar.",
      });
    }

    const summary = await this.database.withTransaction(async (tx) => {
      for (const resolvedRow of validation.resolvedRows) {
        await tx.query(
          `INSERT INTO loja_produtos (loja_id, produto_id, disponivel, updated_at)
           VALUES ($1, $2, $3, now())
           ON CONFLICT (loja_id, produto_id)
           DO UPDATE SET disponivel = EXCLUDED.disponivel, updated_at = now()`,
          [lojaId, resolvedRow.produtoId, resolvedRow.disponivel],
        );

        if (
          resolvedRow.plantaId &&
          resolvedRow.posicaoId &&
          resolvedRow.tipo
        ) {
          await tx.query(
            `INSERT INTO alocacoes (planta_id, posicao_id, produto_id, tipo, dica, updated_at)
             VALUES ($1, $2, $3, $4, $5, now())
             ON CONFLICT (produto_id, planta_id, posicao_id)
             DO UPDATE SET tipo = EXCLUDED.tipo, dica = EXCLUDED.dica, updated_at = now()`,
            [
              resolvedRow.plantaId,
              resolvedRow.posicaoId,
              resolvedRow.produtoId,
              resolvedRow.tipo,
              resolvedRow.dica,
            ],
          );
        }
      }

      const snapshotInfo = await this.commitCatalogoSnapshot(
        tx,
        lojaId,
        principal.id,
      );
      return {
        imported_count: validation.resolvedRows.length,
        versao_catalogo: snapshotInfo.versao_catalogo,
        versao_planta: snapshotInfo.versao_planta,
        versoes: snapshotInfo.versoes,
      };
    });

    return ok(summary);
  }

  async rollbackToVersion(
    principal: AuthenticatedPrincipal,
    lojaId: string,
    targetVersao: number,
  ): Promise<Result<LojaCatalogoWorkspace, AlocacoesDomainError>> {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const verRes = await this.database.query<{ snapshot: unknown }>(
      `SELECT snapshot
         FROM catalogo_versoes
        WHERE loja_id = $1 AND versao_catalogo = $2`,
      [lojaId, targetVersao],
    );
    const versionRow = verRes.rows[0];
    if (!versionRow) {
      return err({
        statusCode: 404,
        message: `Versao ${targetVersao} do catalogo nao encontrada para rollback (somente ultimas 5 versoes sao mantidas).`,
      });
    }

    const parsedSnapshot = v.safeParse(
      CatalogoSnapshotSchema,
      versionRow.snapshot,
    );
    if (!parsedSnapshot.success) {
      return err({
        statusCode: 422,
        message: "Snapshot de catalogo armazenado possui formato invalido.",
      });
    }

    const snapshot: CatalogoSnapshot = parsedSnapshot.output;

    await this.database.withTransaction(async (tx) => {
      await tx.query(`DELETE FROM loja_produtos WHERE loja_id = $1`, [lojaId]);
      for (const lp of snapshot.produtos) {
        await tx.query(
          `INSERT INTO loja_produtos (loja_id, produto_id, disponivel, updated_at)
           SELECT $1, p.id, $3, now()
             FROM produtos p
            WHERE p.id = $2 AND p.rede_id = $4
           ON CONFLICT (loja_id, produto_id)
           DO UPDATE SET disponivel = EXCLUDED.disponivel, updated_at = now()`,
          [lojaId, lp.produto_id, lp.disponivel, auth.data.rede_id],
        );
      }

      const activePlanta = await this.loadActivePlanta(tx, lojaId);
      if (activePlanta) {
        await tx.query(`DELETE FROM alocacoes WHERE planta_id = $1`, [
          activePlanta.id,
        ]);
        for (const al of snapshot.alocacoes) {
          await tx.query(
            `INSERT INTO alocacoes (planta_id, posicao_id, produto_id, tipo, dica, updated_at)
             SELECT $1, pos.id, p.id, $4, $5, now()
               FROM posicoes pos
               JOIN produtos p ON p.id = $3 AND p.rede_id = $6
              WHERE pos.planta_id = $1 AND pos.id = $2
             ON CONFLICT (produto_id, planta_id, posicao_id)
             DO UPDATE SET tipo = EXCLUDED.tipo, dica = EXCLUDED.dica, updated_at = now()`,
            [
              activePlanta.id,
              al.posicao_id,
              al.produto_id,
              al.tipo,
              al.dica,
              auth.data.rede_id,
            ],
          );
        }
      }

      await this.commitCatalogoSnapshot(tx, lojaId, principal.id);
    });

    const workspace = await this.buildWorkspace(
      this.database,
      lojaId,
      auth.data.rede_id,
    );
    return ok({
      ...workspace,
      versao_restaurada_de: targetVersao,
    });
  }

  private async loadCsvLookupMaps(
    redeId: string,
    lojaId: string,
  ): Promise<CsvLookupMaps> {
    const [produtosRes, activePlanta] = await Promise.all([
      this.database.query<{ id: string; codigo_interno: string }>(
        `SELECT id, codigo_interno FROM produtos WHERE rede_id = $1`,
        [redeId],
      ),
      this.loadActivePlanta(this.database, lojaId),
    ]);

    const produtoIdByCodigo = new Map<string, string>();
    for (const p of produtosRes.rows) {
      produtoIdByCodigo.set(p.codigo_interno, p.id);
    }

    const posicaoIdByCodigo = new Map<string, string>();
    if (activePlanta) {
      const posRes = await this.database.query<{ id: string; codigo: string }>(
        `SELECT id, codigo FROM posicoes WHERE planta_id = $1`,
        [activePlanta.id],
      );
      for (const pos of posRes.rows) {
        posicaoIdByCodigo.set(pos.codigo, pos.id);
      }
    }

    return { produtoIdByCodigo, activePlanta, posicaoIdByCodigo };
  }

  private async validateCsvRows(
    redeId: string,
    lojaId: string,
    csvContent: string,
  ): Promise<{
    preview: AlocacaoCsvPreviewResult;
    resolvedRows: ResolvedCsvRow[];
  }> {
    const parsed = parseCsvDocument(csvContent);
    if (!parsed.success) {
      return {
        preview: {
          total_rows: 0,
          valid_count: 0,
          error_count: 1,
          errors: [parsed.error],
          preview_rows: [],
        },
        resolvedRows: [],
      };
    }

    const doc = parsed.data;
    const headerIndex = new Map<string, number>();
    doc.headers.forEach((header, idx) => {
      headerIndex.set(header, idx);
    });

    const missingHeaders = ["codigo_interno", "disponivel"].filter(
      (h) => !headerIndex.has(h),
    );
    if (missingHeaders.length > 0) {
      return {
        preview: {
          total_rows: doc.rows.length,
          valid_count: 0,
          error_count: 1,
          errors: [
            {
              line: 1,
              reason: `Cabecalho obrigatorio ausente: ${missingHeaders.join(", ")}.`,
            },
          ],
          preview_rows: [],
        },
        resolvedRows: [],
      };
    }

    const lookup = await this.loadCsvLookupMaps(redeId, lojaId);
    const errors: CsvValidationError[] = [];
    const previewRows: AlocacaoCsvPreviewRow[] = [];
    const resolvedRows: ResolvedCsvRow[] = [];
    const seenPairs = new Set<string>();

    for (const row of doc.rows) {
      const outcome = validateCsvRow(row, headerIndex, lookup, seenPairs);
      if (outcome.ok) {
        previewRows.push(outcome.previewRow);
        resolvedRows.push(outcome.resolvedRow);
      } else {
        errors.push(outcome.error);
      }
    }

    return {
      preview: {
        total_rows: doc.rows.length,
        valid_count: previewRows.length,
        error_count: errors.length,
        errors,
        preview_rows: previewRows,
      },
      resolvedRows,
    };
  }

  private async commitCatalogoSnapshot(
    tx: SqlExecutor,
    lojaId: string,
    actorId: string,
  ): Promise<{
    versao_catalogo: number;
    versao_planta: number;
    versoes: CatalogoVersaoSummaryRecord[];
  }> {
    const bumpRes = await tx.query<{ versao_catalogo: number }>(
      `UPDATE lojas
          SET versao_catalogo = versao_catalogo + 1
        WHERE id = $1
        RETURNING versao_catalogo`,
      [lojaId],
    );
    const nextVersao = firstRowOrThrow(
      bumpRes.rows,
      "Falha ao incrementar versao_catalogo.",
    ).versao_catalogo;

    const [lpRes, activePlanta] = await Promise.all([
      tx.query<{ produto_id: string; disponivel: boolean }>(
        `SELECT produto_id, disponivel
           FROM loja_produtos
          WHERE loja_id = $1
          ORDER BY produto_id ASC`,
        [lojaId],
      ),
      this.loadActivePlanta(tx, lojaId),
    ]);

    const alocacoesSnapshot: CatalogoSnapshot["alocacoes"] = [];
    if (activePlanta) {
      const alRes = await tx.query<{
        produto_id: string;
        posicao_id: string;
        tipo: string;
        dica: string | null;
      }>(
        `SELECT produto_id, posicao_id, tipo, dica
           FROM alocacoes
          WHERE planta_id = $1
          ORDER BY produto_id ASC, posicao_id ASC`,
        [activePlanta.id],
      );
      for (const row of alRes.rows) {
        alocacoesSnapshot.push({
          produto_id: row.produto_id,
          posicao_id: row.posicao_id,
          tipo: toAlocacaoTipo(row.tipo),
          dica: row.dica,
        });
      }
    }

    const snapshot: CatalogoSnapshot = {
      produtos: lpRes.rows.map((r) => ({
        produto_id: r.produto_id,
        disponivel: r.disponivel,
      })),
      alocacoes: alocacoesSnapshot,
    };

    await tx.query(
      `INSERT INTO catalogo_versoes (
         loja_id, versao_catalogo, snapshot, publicada_por
       ) VALUES ($1, $2, $3::jsonb, $4)`,
      [lojaId, nextVersao, JSON.stringify(snapshot), actorId],
    );

    await tx.query(
      `DELETE FROM catalogo_versoes
        WHERE loja_id = $1
          AND id NOT IN (
            SELECT id
              FROM catalogo_versoes
             WHERE loja_id = $1
             ORDER BY versao_catalogo DESC
             LIMIT $2
          )`,
      [lojaId, MAX_KEPT_CATALOGO_VERSIONS],
    );

    const versoes = await this.loadVersoes(tx, lojaId);
    return {
      versao_catalogo: nextVersao,
      versao_planta: activePlanta?.versao_planta ?? 0,
      versoes,
    };
  }

  private async loadLojaProdutos(
    executor: SqlExecutor,
    lojaId: string,
    redeId: string,
    activePlantaId: string | null,
    filter?: { query?: string | undefined; ean?: string | undefined },
  ): Promise<LojaProdutoCatalogoRecord[]> {
    const params: Array<string> = [lojaId, redeId];
    const whereParts: string[] = ["p.rede_id = $2"];

    const search = filter?.query?.trim() ?? "";
    if (search.length > 0) {
      params.push(`%${search}%`);
      whereParts.push(buildProdutoSearchCondition(2, params.length));
    }

    if (filter?.ean) {
      params.push(filter.ean);
      whereParts.push(
        `EXISTS (
          SELECT 1 FROM produto_eans pe_exact
           WHERE pe_exact.produto_id = p.id
             AND pe_exact.rede_id = $2
             AND pe_exact.ean = $${params.length}
        )`,
      );
    }

    const limitClause = filter?.ean ? "LIMIT 1" : "";
    const produtosRes = await executor.query<LojaProdutoSqlRow>(
      `SELECT p.id, p.rede_id, p.codigo_interno, p.nome, p.marca, p.categoria,
              p.sinonimos, p.foto_url, p.miniatura_url,
              COALESCE(lp.disponivel, p.disponivel) AS disponivel_na_loja
         FROM produtos p
         LEFT JOIN loja_produtos lp
           ON lp.produto_id = p.id AND lp.loja_id = $1
        WHERE ${whereParts.join(" AND ")}
        ORDER BY p.nome ASC, p.codigo_interno ASC
        ${limitClause}`,
      params,
    );

    const produtoIds = produtosRes.rows.map((r) => r.id);
    const [eansMap, alocacoesMap] = await Promise.all([
      loadEansByProdutoIds(executor, redeId, produtoIds),
      activePlantaId
        ? this.loadAlocacoesByProdutoIds(executor, activePlantaId, produtoIds)
        : Promise.resolve(new Map<string, AlocacaoRecord[]>()),
    ]);

    return produtosRes.rows.map((row) => ({
      id: row.id,
      rede_id: row.rede_id,
      codigo_interno: row.codigo_interno,
      nome: row.nome,
      marca: row.marca,
      categoria: row.categoria,
      sinonimos: row.sinonimos ?? [],
      eans: eansMap.get(row.id) ?? [],
      foto_url: row.foto_url,
      miniatura_url: row.miniatura_url,
      disponivel_na_loja: row.disponivel_na_loja,
      alocacoes: alocacoesMap.get(row.id) ?? [],
    }));
  }

  private async buildWorkspace(
    executor: SqlExecutor,
    lojaId: string,
    redeId: string,
    query?: string,
  ): Promise<LojaCatalogoWorkspace> {
    const activePlanta = await this.loadActivePlanta(executor, lojaId);

    const [lojaRes, posicoes, produtos, versoes] = await Promise.all([
      executor.query<{ versao_catalogo: number }>(
        `SELECT versao_catalogo FROM lojas WHERE id = $1`,
        [lojaId],
      ),
      activePlanta
        ? this.loadPosicoes(executor, activePlanta.id)
        : Promise.resolve([]),
      this.loadLojaProdutos(
        executor,
        lojaId,
        redeId,
        activePlanta?.id ?? null,
        { query },
      ),
      this.loadVersoes(executor, lojaId),
    ]);

    return {
      loja_id: lojaId,
      versao_catalogo: lojaRes.rows[0]?.versao_catalogo ?? 0,
      versao_planta: activePlanta?.versao_planta ?? 0,
      posicoes,
      produtos,
      versoes,
    };
  }

  private async loadActivePlanta(
    executor: SqlExecutor,
    lojaId: string,
  ): Promise<ActivePlantaInfo | null> {
    const res = await executor.query<ActivePlantaInfo>(
      `SELECT id, versao_planta
         FROM plantas
        WHERE loja_id = $1 AND ativa = TRUE
        LIMIT 1`,
      [lojaId],
    );
    return res.rows[0] ?? null;
  }

  private async loadPosicoes(
    executor: SqlExecutor,
    plantaId: string,
  ): Promise<PosicaoResumoRecord[]> {
    const res = await executor.query<PosicaoResumoRecord>(
      `SELECT id, codigo, corredor, lado, secao_id
         FROM posicoes
        WHERE planta_id = $1
        ORDER BY corredor ASC, lado ASC, codigo ASC`,
      [plantaId],
    );
    return res.rows;
  }

  private async loadAlocacoesByProdutoIds(
    executor: SqlExecutor,
    plantaId: string,
    produtoIds: string[],
  ): Promise<Map<string, AlocacaoRecord[]>> {
    const map = new Map<string, AlocacaoRecord[]>();
    if (produtoIds.length === 0) return map;
    const res = await executor.query<AlocacaoSqlRow>(
      `SELECT a.id, a.planta_id, a.posicao_id, pos.codigo AS posicao_codigo,
              pos.corredor, pos.lado, a.produto_id, a.tipo, a.dica, a.updated_at
         FROM alocacoes a
         JOIN posicoes pos
           ON pos.planta_id = a.planta_id AND pos.id = a.posicao_id
        WHERE a.planta_id = $1 AND a.produto_id = ANY($2::uuid[])
        ORDER BY CASE WHEN a.tipo = 'principal' THEN 0 ELSE 1 END, pos.codigo ASC`,
      [plantaId, produtoIds],
    );
    for (const row of res.rows) {
      const list = map.get(row.produto_id) ?? [];
      list.push(mapAlocacaoRow(row));
      map.set(row.produto_id, list);
    }
    return map;
  }

  private async loadVersoes(
    executor: SqlExecutor,
    lojaId: string,
  ): Promise<CatalogoVersaoSummaryRecord[]> {
    const res = await executor.query<VersaoSqlRow>(
      `SELECT id, loja_id, versao_catalogo, publicada_por, publicada_em
         FROM catalogo_versoes
        WHERE loja_id = $1
        ORDER BY versao_catalogo DESC
        LIMIT $2`,
      [lojaId, MAX_KEPT_CATALOGO_VERSIONS],
    );
    return res.rows.map(mapVersaoRow);
  }
}
