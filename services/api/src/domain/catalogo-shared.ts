import type { SqlExecutor } from "../infra/database.js";

export interface CsvValidationError {
  readonly line: number;
  readonly reason: string;
}

export const EAN_REGEX = /^\d{8,14}$/;

interface EanSqlRow {
  produto_id: string;
  ean: string;
}

export function normalizeOptionalText(
  value: string | null | undefined,
): string | null {
  if (value === null || value === undefined) return null;
  const trimmed = value.trim();
  return trimmed.length > 0 ? trimmed : null;
}

export function buildProdutoSearchCondition(
  redeParamIndex: number,
  patternParamIndex: number,
): string {
  return `(
    p.codigo_interno ILIKE $${patternParamIndex}
    OR p.nome ILIKE $${patternParamIndex}
    OR COALESCE(p.marca, '') ILIKE $${patternParamIndex}
    OR COALESCE(p.categoria, '') ILIKE $${patternParamIndex}
    OR array_to_string(p.sinonimos, ' ') ILIKE $${patternParamIndex}
    OR EXISTS (
      SELECT 1 FROM produto_eans pe
       WHERE pe.produto_id = p.id
         AND pe.rede_id = $${redeParamIndex}
         AND pe.ean ILIKE $${patternParamIndex}
    )
  )`;
}

export async function loadEansByProdutoIds(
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
