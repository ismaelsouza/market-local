import { randomUUID } from "node:crypto";
import sharp from "sharp";
import {
  firstRowOrThrow,
  type DatabaseClient,
  type SqlExecutor,
} from "../infra/database.js";
import type { ObjectStorage } from "../infra/object-storage.js";
import { err, ok, type Result } from "../types/result.js";
import { parseCsvDocument } from "./csv-parser.js";
import type { AuthenticatedPrincipal } from "./roles.js";

const MAX_FOTO_BYTES = 5 * 1024 * 1024;
const FOTO_ORIGINAL_MAX_PX = 1200;
const FOTO_MINIATURA_PX = 180;
const ALLOWED_FOTO_TYPES = new Set([
  "image/jpeg",
  "image/png",
  "image/webp",
]);
const EAN_REGEX = /^\d{8,14}$/;

export interface CsvValidationErrorItem {
  readonly line: number;
  readonly reason: string;
}

export interface CatalogoDomainError {
  readonly statusCode: 400 | 403 | 404 | 409 | 413 | 422;
  readonly message: string;
  readonly code?: string;
  readonly errors?: CsvValidationErrorItem[];
}

export interface ProdutoRecord {
  readonly id: string;
  readonly rede_id: string;
  readonly codigo_interno: string;
  readonly nome: string;
  readonly marca: string | null;
  readonly categoria: string | null;
  readonly sinonimos: string[];
  readonly eans: string[];
  readonly foto_storage_key: string | null;
  readonly miniatura_storage_key: string | null;
  readonly foto_url: string | null;
  readonly miniatura_url: string | null;
  readonly disponivel: boolean;
  readonly created_at: string;
  readonly updated_at: string;
}

export interface UpsertProdutoInput {
  readonly codigo_interno: string;
  readonly nome: string;
  readonly marca?: string | null | undefined;
  readonly categoria?: string | null | undefined;
  readonly eans: string[];
  readonly sinonimos: string[];
  readonly disponivel?: boolean | undefined;
}

export interface UploadFotoInput {
  readonly file_name: string;
  readonly content_type: string;
  readonly content_base64: string;
}

export interface CsvPreviewRow {
  readonly line: number;
  readonly codigo_interno: string;
  readonly nome: string;
  readonly marca: string | null;
  readonly categoria: string | null;
  readonly eans: string[];
  readonly sinonimos: string[];
}

export interface CsvPreviewResult {
  readonly total_rows: number;
  readonly valid_count: number;
  readonly error_count: number;
  readonly errors: CsvValidationErrorItem[];
  readonly preview_rows: CsvPreviewRow[];
}

export interface CsvConfirmResult {
  readonly imported_count: number;
  readonly created_count: number;
  readonly updated_count: number;
}

export interface CsvTemplatePayload {
  readonly fileName: string;
  readonly contentType: string;
  readonly content: string;
}

export interface FotoBytesPayload {
  readonly body: Uint8Array;
  readonly contentType: string;
}

interface ProdutoSqlRow {
  id: string;
  rede_id: string;
  codigo_interno: string;
  nome: string;
  marca: string | null;
  categoria: string | null;
  sinonimos: string[] | null;
  foto_storage_key: string | null;
  miniatura_storage_key: string | null;
  foto_url: string | null;
  miniatura_url: string | null;
  disponivel: boolean;
  created_at: Date;
  updated_at: Date;
}

interface EanSqlRow {
  produto_id: string;
  ean: string;
}

function isPgUniqueViolation(error: unknown): boolean {
  if (typeof error !== "object" || error === null) return false;
  if ("code" in error) {
    return error.code === "23505";
  }
  return false;
}

function requireCatalogoRedeId(
  principal: AuthenticatedPrincipal,
): Result<string, CatalogoDomainError> {
  if (principal.role === "admin_plataforma" || !principal.rede_id) {
    return err({
      statusCode: 403,
      message:
        "Catalogo de Produtos pertence exclusivamente a operacao de uma Rede.",
    });
  }
  return ok(principal.rede_id);
}

function normalizeEans(rawEans: readonly string[]): Result<string[], string> {
  const seen = new Set<string>();
  const normalized: string[] = [];
  for (const raw of rawEans) {
    const clean = raw.trim();
    if (clean.length === 0) {
      return err("EAN nao pode ser vazio na lista.");
    }
    if (!EAN_REGEX.test(clean)) {
      return err(`EAN '${clean}' invalido (use 8 a 14 digitos numericos).`);
    }
    if (!seen.has(clean)) {
      seen.add(clean);
      normalized.push(clean);
    }
  }
  return ok(normalized);
}

function normalizeSinonimos(raw: readonly string[]): string[] {
  const seen = new Set<string>();
  const result: string[] = [];
  for (const item of raw) {
    const clean = item.trim();
    if (clean.length > 0 && !seen.has(clean)) {
      seen.add(clean);
      result.push(clean);
    }
  }
  return result;
}

function normalizeOptionalText(value: string | null | undefined): string | null {
  if (value === null || value === undefined) return null;
  const trimmed = value.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function mapProdutoRow(
  row: ProdutoSqlRow,
  eans: string[],
): ProdutoRecord {
  return {
    id: row.id,
    rede_id: row.rede_id,
    codigo_interno: row.codigo_interno,
    nome: row.nome,
    marca: row.marca,
    categoria: row.categoria,
    sinonimos: row.sinonimos ?? [],
    eans,
    foto_storage_key: row.foto_storage_key,
    miniatura_storage_key: row.miniatura_storage_key,
    foto_url: row.foto_url,
    miniatura_url: row.miniatura_url,
    disponivel: row.disponivel,
    created_at: row.created_at.toISOString(),
    updated_at: row.updated_at.toISOString(),
  };
}

export class CatalogoService {
  constructor(
    private readonly database: DatabaseClient,
    private readonly objectStorage: ObjectStorage,
  ) {}

  async listProdutos(
    principal: AuthenticatedPrincipal,
    query?: string,
  ): Promise<Result<ProdutoRecord[], CatalogoDomainError>> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;
    const redeId = redeCheck.data;

    const search = query?.trim() ?? "";
    const rowsResult =
      search.length > 0
        ? await this.database.query<ProdutoSqlRow>(
            `SELECT p.id, p.rede_id, p.codigo_interno, p.nome, p.marca, p.categoria,
                    p.sinonimos, p.foto_storage_key, p.miniatura_storage_key,
                    p.foto_url, p.miniatura_url, p.disponivel, p.created_at, p.updated_at
               FROM produtos p
              WHERE p.rede_id = $1
                AND (
                  p.codigo_interno ILIKE $2
                  OR p.nome ILIKE $2
                  OR COALESCE(p.marca, '') ILIKE $2
                  OR COALESCE(p.categoria, '') ILIKE $2
                  OR array_to_string(p.sinonimos, ' ') ILIKE $2
                  OR EXISTS (
                    SELECT 1 FROM produto_eans pe
                     WHERE pe.produto_id = p.id
                       AND pe.rede_id = $1
                       AND pe.ean ILIKE $2
                  )
                )
              ORDER BY p.nome ASC, p.codigo_interno ASC`,
            [redeId, `%${search}%`],
          )
        : await this.database.query<ProdutoSqlRow>(
            `SELECT p.id, p.rede_id, p.codigo_interno, p.nome, p.marca, p.categoria,
                    p.sinonimos, p.foto_storage_key, p.miniatura_storage_key,
                    p.foto_url, p.miniatura_url, p.disponivel, p.created_at, p.updated_at
               FROM produtos p
              WHERE p.rede_id = $1
              ORDER BY p.nome ASC, p.codigo_interno ASC`,
            [redeId],
          );

    if (rowsResult.rows.length === 0) {
      return ok([]);
    }

    const produtoIds = rowsResult.rows.map((r) => r.id);
    const eansMap = await this.loadEansByProdutoIds(
      this.database,
      redeId,
      produtoIds,
    );

    return ok(
      rowsResult.rows.map((row) =>
        mapProdutoRow(row, eansMap.get(row.id) ?? []),
      ),
    );
  }

  async getProduto(
    principal: AuthenticatedPrincipal,
    produtoId: string,
  ): Promise<Result<ProdutoRecord, CatalogoDomainError>> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;
    const redeId = redeCheck.data;

    const record = await this.loadSingleProduto(this.database, redeId, produtoId);
    if (!record) {
      return err({ statusCode: 404, message: "Produto nao encontrado nesta Rede." });
    }
    return ok(record);
  }

  async createProduto(
    principal: AuthenticatedPrincipal,
    input: UpsertProdutoInput,
  ): Promise<Result<ProdutoRecord, CatalogoDomainError>> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;
    const redeId = redeCheck.data;

    const eansChecked = normalizeEans(input.eans);
    if (!eansChecked.success) {
      return err({ statusCode: 400, message: eansChecked.error });
    }
    const sinonimos = normalizeSinonimos(input.sinonimos);

    try {
      const created = await this.database.withTransaction(async (tx) => {
        const inserted = await tx.query<ProdutoSqlRow>(
          `INSERT INTO produtos (
             rede_id, codigo_interno, nome, marca, categoria, sinonimos, disponivel
           ) VALUES ($1, $2, $3, $4, $5, $6, $7)
           RETURNING id, rede_id, codigo_interno, nome, marca, categoria,
                     sinonimos, foto_storage_key, miniatura_storage_key,
                     foto_url, miniatura_url, disponivel, created_at, updated_at`,
          [
            redeId,
            input.codigo_interno.trim(),
            input.nome.trim(),
            normalizeOptionalText(input.marca),
            normalizeOptionalText(input.categoria),
            sinonimos,
            input.disponivel ?? true,
          ],
        );
        const row = firstRowOrThrow(inserted.rows, "Falha ao criar Produto.");
        await this.replaceEans(tx, row.id, redeId, eansChecked.data);
        return mapProdutoRow(row, eansChecked.data);
      });
      return ok(created);
    } catch (error: unknown) {
      if (isPgUniqueViolation(error)) {
        return err({
          statusCode: 409,
          code: "DUPLICATE_CODIGO_INTERNO",
          message: `Ja existe Produto com codigo_interno '${input.codigo_interno.trim()}' nesta Rede.`,
        });
      }
      throw error;
    }
  }

  async updateProduto(
    principal: AuthenticatedPrincipal,
    produtoId: string,
    input: UpsertProdutoInput,
  ): Promise<Result<ProdutoRecord, CatalogoDomainError>> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;
    const redeId = redeCheck.data;

    const eansChecked = normalizeEans(input.eans);
    if (!eansChecked.success) {
      return err({ statusCode: 400, message: eansChecked.error });
    }
    const sinonimos = normalizeSinonimos(input.sinonimos);

    try {
      const updated = await this.database.withTransaction(async (tx) => {
        const res = await tx.query<ProdutoSqlRow>(
          `UPDATE produtos
              SET codigo_interno = $3,
                  nome = $4,
                  marca = $5,
                  categoria = $6,
                  sinonimos = $7,
                  disponivel = COALESCE($8, disponivel),
                  updated_at = now()
            WHERE id = $1 AND rede_id = $2
            RETURNING id, rede_id, codigo_interno, nome, marca, categoria,
                      sinonimos, foto_storage_key, miniatura_storage_key,
                      foto_url, miniatura_url, disponivel, created_at, updated_at`,
          [
            produtoId,
            redeId,
            input.codigo_interno.trim(),
            input.nome.trim(),
            normalizeOptionalText(input.marca),
            normalizeOptionalText(input.categoria),
            sinonimos,
            input.disponivel ?? null,
          ],
        );
        const row = res.rows[0];
        if (!row) {
          return null;
        }
        await this.replaceEans(tx, row.id, redeId, eansChecked.data);
        return mapProdutoRow(row, eansChecked.data);
      });

      if (!updated) {
        return err({ statusCode: 404, message: "Produto nao encontrado nesta Rede." });
      }
      return ok(updated);
    } catch (error: unknown) {
      if (isPgUniqueViolation(error)) {
        return err({
          statusCode: 409,
          code: "DUPLICATE_CODIGO_INTERNO",
          message: `Ja existe Produto com codigo_interno '${input.codigo_interno.trim()}' nesta Rede.`,
        });
      }
      throw error;
    }
  }

  async uploadFoto(
    principal: AuthenticatedPrincipal,
    produtoId: string,
    input: UploadFotoInput,
  ): Promise<Result<ProdutoRecord, CatalogoDomainError>> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;
    const redeId = redeCheck.data;

    if (!ALLOWED_FOTO_TYPES.has(input.content_type)) {
      return err({
        statusCode: 400,
        message: "Formato de foto nao suportado. Envie JPEG, PNG ou WebP.",
      });
    }

    const bytes = Buffer.from(input.content_base64, "base64");
    if (bytes.length === 0) {
      return err({ statusCode: 400, message: "Arquivo de foto vazio." });
    }
    if (bytes.length > MAX_FOTO_BYTES) {
      return err({
        statusCode: 413,
        message: "Foto excede o limite de 5 MB.",
      });
    }

    const existing = await this.loadSingleProduto(this.database, redeId, produtoId);
    if (!existing) {
      return err({ statusCode: 404, message: "Produto nao encontrado nesta Rede." });
    }

    let originalWebp: Buffer;
    let thumbWebp: Buffer;
    try {
      originalWebp = await sharp(bytes)
        .rotate()
        .resize({
          width: FOTO_ORIGINAL_MAX_PX,
          height: FOTO_ORIGINAL_MAX_PX,
          fit: "inside",
          withoutEnlargement: true,
        })
        .webp({ quality: 82 })
        .toBuffer();

      thumbWebp = await sharp(bytes)
        .rotate()
        .resize({
          width: FOTO_MINIATURA_PX,
          height: FOTO_MINIATURA_PX,
          fit: "inside",
          withoutEnlargement: false,
        })
        .webp({ quality: 80 })
        .toBuffer();
    } catch {
      return err({
        statusCode: 400,
        message: "Imagem invalida ou corrompida.",
      });
    }

    const versionId = randomUUID();
    const originalKey = `redes/${redeId}/catalogo/produtos/${produtoId}/original-${versionId}.webp`;
    const miniaturaKey = `redes/${redeId}/catalogo/produtos/${produtoId}/miniatura-${versionId}.webp`;

    const [putOriginal, putMiniatura] = await Promise.all([
      this.objectStorage.putObject(originalKey, originalWebp, "image/webp"),
      this.objectStorage.putObject(miniaturaKey, thumbWebp, "image/webp"),
    ]);

    if (!putOriginal.success || !putMiniatura.success) {
      return err({
        statusCode: 400,
        message: "Falha ao gravar imagens otimizadas no armazenamento S3.",
      });
    }

    const fotoUrl = `/catalogo/produtos/${produtoId}/foto/original`;
    const miniaturaUrl = `/catalogo/produtos/${produtoId}/foto/miniatura`;

    const updatedRes = await this.database.query<ProdutoSqlRow>(
      `UPDATE produtos
          SET foto_storage_key = $3,
              miniatura_storage_key = $4,
              foto_url = $5,
              miniatura_url = $6,
              updated_at = now()
        WHERE id = $1 AND rede_id = $2
        RETURNING id, rede_id, codigo_interno, nome, marca, categoria,
                  sinonimos, foto_storage_key, miniatura_storage_key,
                  foto_url, miniatura_url, disponivel, created_at, updated_at`,
      [produtoId, redeId, originalKey, miniaturaKey, fotoUrl, miniaturaUrl],
    );
    const row = updatedRes.rows[0];
    if (!row) {
      return err({ statusCode: 404, message: "Produto nao encontrado nesta Rede." });
    }
    return ok(mapProdutoRow(row, existing.eans));
  }

  async downloadFoto(
    principal: AuthenticatedPrincipal,
    produtoId: string,
    variant: "original" | "miniatura",
  ): Promise<Result<FotoBytesPayload, CatalogoDomainError>> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;
    const redeId = redeCheck.data;

    const existing = await this.loadSingleProduto(this.database, redeId, produtoId);
    if (!existing) {
      return err({ statusCode: 404, message: "Produto nao encontrado nesta Rede." });
    }

    const key =
      variant === "miniatura"
        ? existing.miniatura_storage_key
        : existing.foto_storage_key;
    if (!key) {
      return err({ statusCode: 404, message: "Produto sem foto cadastrada." });
    }

    const fetched = await this.objectStorage.getObject(key);
    if (!fetched.success) {
      return err({ statusCode: 404, message: "Arquivo de foto nao encontrado." });
    }
    return ok(fetched.data);
  }

  getCsvTemplate(
    principal: AuthenticatedPrincipal,
  ): Result<CsvTemplatePayload, CatalogoDomainError> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;

    const content = [
      "codigo_interno,nome,marca,categoria,eans,sinonimos",
      "COD-001,Arroz Tipo 1 5kg,Tio Joao,Graos,7891234567895|7891234567896,arroz branco|pacote 5kg",
      "COD-002,Cafe Torrado e Moido 500g,Pilao,Mercearia,7891000100103,cafe tradicional|cafe em po",
    ].join("\n");

    return ok({
      fileName: "modelo-catalogo-produtos.csv",
      contentType: "text/csv; charset=utf-8",
      content,
    });
  }

  previewCsv(
    principal: AuthenticatedPrincipal,
    csvContent: string,
  ): Result<CsvPreviewResult, CatalogoDomainError> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;

    const parsed = parseCsvDocument(csvContent);
    if (!parsed.success) {
      return ok({
        total_rows: 0,
        valid_count: 0,
        error_count: 1,
        errors: [parsed.error],
        preview_rows: [],
      });
    }

    const doc = parsed.data;
    const headerIndex = new Map<string, number>();
    doc.headers.forEach((header, idx) => {
      headerIndex.set(header, idx);
    });

    const missingHeaders = ["codigo_interno", "nome"].filter(
      (reqHeader) => !headerIndex.has(reqHeader),
    );
    if (missingHeaders.length > 0) {
      return ok({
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
      });
    }

    const multiItemSeparator = doc.delimiter === ";" ? "|" : /[|;]/;
    const seenCodes = new Set<string>();
    const errors: CsvValidationErrorItem[] = [];
    const previewRows: CsvPreviewRow[] = [];

    const readCell = (values: string[], col: string): string => {
      const idx = headerIndex.get(col);
      if (idx === undefined) return "";
      return (values[idx] ?? "").trim();
    };

    for (const row of doc.rows) {
      const reasons: string[] = [];
      const codigo = readCell(row.values, "codigo_interno");
      const nome = readCell(row.values, "nome");
      const marca = normalizeOptionalText(readCell(row.values, "marca"));
      const categoria = normalizeOptionalText(readCell(row.values, "categoria"));
      const rawEans = readCell(row.values, "eans");
      const rawSinonimos = readCell(row.values, "sinonimos");

      if (codigo.length === 0) {
        reasons.push("codigo_interno obrigatorio");
      } else if (seenCodes.has(codigo)) {
        reasons.push(`codigo_interno '${codigo}' duplicado na planilha`);
      } else {
        seenCodes.add(codigo);
      }

      if (nome.length === 0) {
        reasons.push("nome obrigatorio");
      }

      const rawEanTokens =
        rawEans.length === 0
          ? []
          : rawEans
              .split(multiItemSeparator)
              .map((token) => token.trim())
              .filter((token) => token.length > 0);
      const eanResult = normalizeEans(rawEanTokens);
      if (!eanResult.success) {
        reasons.push(eanResult.error);
      }

      const sinonimos =
        rawSinonimos.length === 0
          ? []
          : normalizeSinonimos(rawSinonimos.split(multiItemSeparator));

      if (reasons.length > 0) {
        errors.push({ line: row.line, reason: reasons.join("; ") });
      } else if (eanResult.success) {
        previewRows.push({
          line: row.line,
          codigo_interno: codigo,
          nome,
          marca,
          categoria,
          eans: eanResult.data,
          sinonimos,
        });
      }
    }

    return ok({
      total_rows: doc.rows.length,
      valid_count: previewRows.length,
      error_count: errors.length,
      errors,
      preview_rows: previewRows,
    });
  }

  async confirmCsv(
    principal: AuthenticatedPrincipal,
    csvContent: string,
  ): Promise<Result<CsvConfirmResult, CatalogoDomainError>> {
    const redeCheck = requireCatalogoRedeId(principal);
    if (!redeCheck.success) return redeCheck;
    const redeId = redeCheck.data;

    const preview = this.previewCsv(principal, csvContent);
    if (!preview.success) return preview;

    if (preview.data.error_count > 0) {
      return err({
        statusCode: 422,
        code: "CSV_VALIDATION_FAILED",
        message: "Corrija os erros da planilha antes de confirmar a importacao.",
        errors: preview.data.errors,
      });
    }

    if (preview.data.preview_rows.length === 0) {
      return err({
        statusCode: 422,
        code: "CSV_EMPTY",
        message: "Planilha CSV nao contem linhas de Produto para importar.",
      });
    }

    const summary = await this.database.withTransaction(async (tx) => {
      let createdCount = 0;
      let updatedCount = 0;

      for (const item of preview.data.preview_rows) {
        const existingRes = await tx.query<{ id: string }>(
          `SELECT id
             FROM produtos
            WHERE rede_id = $1 AND codigo_interno = $2`,
          [redeId, item.codigo_interno],
        );

        let produtoId: string;
        if (existingRes.rows[0]) {
          produtoId = existingRes.rows[0].id;
          await tx.query(
            `UPDATE produtos
                SET nome = $3,
                    marca = $4,
                    categoria = $5,
                    sinonimos = $6,
                    updated_at = now()
              WHERE id = $1 AND rede_id = $2`,
            [
              produtoId,
              redeId,
              item.nome,
              item.marca,
              item.categoria,
              item.sinonimos,
            ],
          );
          updatedCount++;
        } else {
          const inserted = await tx.query<{ id: string }>(
            `INSERT INTO produtos (
               rede_id, codigo_interno, nome, marca, categoria, sinonimos, disponivel
             ) VALUES ($1, $2, $3, $4, $5, $6, TRUE)
             RETURNING id`,
            [
              redeId,
              item.codigo_interno,
              item.nome,
              item.marca,
              item.categoria,
              item.sinonimos,
            ],
          );
          produtoId = firstRowOrThrow(
            inserted.rows,
            "Falha ao inserir Produto do CSV.",
          ).id;
          createdCount++;
        }

        await this.replaceEans(tx, produtoId, redeId, item.eans);
      }

      return {
        imported_count: createdCount + updatedCount,
        created_count: createdCount,
        updated_count: updatedCount,
      };
    });

    return ok(summary);
  }

  private async loadSingleProduto(
    executor: SqlExecutor,
    redeId: string,
    produtoId: string,
  ): Promise<ProdutoRecord | null> {
    const res = await executor.query<ProdutoSqlRow>(
      `SELECT id, rede_id, codigo_interno, nome, marca, categoria,
              sinonimos, foto_storage_key, miniatura_storage_key,
              foto_url, miniatura_url, disponivel, created_at, updated_at
         FROM produtos
        WHERE id = $1 AND rede_id = $2`,
      [produtoId, redeId],
    );
    const row = res.rows[0];
    if (!row) return null;

    const eansMap = await this.loadEansByProdutoIds(executor, redeId, [row.id]);
    return mapProdutoRow(row, eansMap.get(row.id) ?? []);
  }

  private async loadEansByProdutoIds(
    executor: SqlExecutor,
    redeId: string,
    produtoIds: string[],
  ): Promise<Map<string, string[]>> {
    const map = new Map<string, string[]>();
    if (produtoIds.length === 0) return map;

    const res = await executor.query<EanSqlRow>(
      `SELECT produto_id, ean
         FROM produto_eans
        WHERE rede_id = $1 AND produto_id = ANY($2::uuid[])
        ORDER BY ean ASC`,
      [redeId, produtoIds],
    );
    for (const row of res.rows) {
      const list = map.get(row.produto_id) ?? [];
      list.push(row.ean);
      map.set(row.produto_id, list);
    }
    return map;
  }

  private async replaceEans(
    tx: SqlExecutor,
    produtoId: string,
    redeId: string,
    eans: string[],
  ): Promise<void> {
    await tx.query(
      `DELETE FROM produto_eans
        WHERE produto_id = $1 AND rede_id = $2`,
      [produtoId, redeId],
    );
    for (const ean of eans) {
      await tx.query(
        `INSERT INTO produto_eans (produto_id, rede_id, ean)
         VALUES ($1, $2, $3)`,
        [produtoId, redeId, ean],
      );
    }
  }
}
