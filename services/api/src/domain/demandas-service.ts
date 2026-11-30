import type { DatabaseClient } from "../infra/database.js";
import { err, ok, type Result } from "../types/result.js";
import { normalizeOptionalText } from "./catalogo-shared.js";
import { authorizeLojaAccess } from "./loja-access.js";
import type { AuthenticatedPrincipal } from "./roles.js";

export type OutboxEventTipo =
  | "avisar_loja_mapear"
  | "chegada_confirmada"
  | "busca_sem_alocacao"
  | "navegacao_iniciada"
  | "recalibracao_ou_perda_tracking";

export interface OutboxEventInput {
  readonly idempotency_key: string;
  readonly tipo: OutboxEventTipo;
  readonly produto_id?: string | null | undefined;
  readonly termo_busca?: string | null | undefined;
  readonly payload?: Record<string, unknown> | undefined;
  readonly occurred_at?: string | null | undefined;
}

export interface IngestOutboxBatchResult {
  readonly rede_id: string;
  readonly loja_id: string;
  readonly accepted: number;
  readonly duplicates: number;
  readonly rejected: number;
  readonly processed_keys: string[];
}

export interface DemandaSemLocalizacaoRecord {
  readonly produto_id: string;
  readonly codigo_interno: string;
  readonly nome: string;
  readonly marca: string | null;
  readonly categoria: string | null;
  readonly avisar_loja_count: number;
  readonly busca_sem_alocacao_count: number;
  readonly total_demandas: number;
  readonly ultima_demanda_em: string;
}

export interface DemandasDomainError {
  readonly statusCode: 400 | 403 | 404;
  readonly message: string;
}

interface DemandaSqlRow {
  produto_id: string;
  codigo_interno: string;
  nome: string;
  marca: string | null;
  categoria: string | null;
  avisar_loja_count: number;
  busca_sem_alocacao_count: number;
  total_demandas: number;
  ultima_demanda_em: Date;
}

export class DemandasService {
  constructor(private readonly database: DatabaseClient) {}

  async ingestOutboxBatch(
    lojaId: string,
    events: readonly OutboxEventInput[],
  ): Promise<Result<IngestOutboxBatchResult, DemandasDomainError>> {
    const lojaRes = await this.database.query<{ id: string; rede_id: string }>(
      `SELECT id, rede_id FROM lojas WHERE id = $1 LIMIT 1`,
      [lojaId],
    );
    const loja = lojaRes.rows[0];
    if (!loja) {
      return err({ statusCode: 404, message: "Loja nao encontrada." });
    }

    const candidateProdutoIds = [
      ...new Set(
        events
          .map((e) => e.produto_id)
          .filter((id): id is string => typeof id === "string" && id.length > 0),
      ),
    ];

    const validProdutoIds = new Set<string>();
    if (candidateProdutoIds.length > 0) {
      const prodRes = await this.database.query<{ id: string }>(
        `SELECT id
           FROM produtos
          WHERE rede_id = $1 AND id = ANY($2::uuid[])`,
        [loja.rede_id, candidateProdutoIds],
      );
      for (const row of prodRes.rows) {
        validProdutoIds.add(row.id);
      }
    }

    let accepted = 0;
    let duplicates = 0;
    let rejected = 0;
    const processedKeys: string[] = [];

    await this.database.withTransaction(async (tx) => {
      for (const event of events) {
        const produtoId = event.produto_id ?? null;
        if (produtoId !== null && !validProdutoIds.has(produtoId)) {
          rejected++;
          continue;
        }

        const inserted = await tx.query<{ id: string }>(
          `INSERT INTO outbox_eventos (
             loja_id, rede_id, idempotency_key, tipo, produto_id,
             termo_busca, payload, occurred_at
           ) VALUES (
             $1, $2, $3, $4, $5, $6, $7::jsonb, COALESCE($8::timestamptz, now())
           )
           ON CONFLICT (idempotency_key) DO NOTHING
           RETURNING id`,
          [
            loja.id,
            loja.rede_id,
            event.idempotency_key.trim(),
            event.tipo,
            produtoId,
            normalizeOptionalText(event.termo_busca),
            JSON.stringify(event.payload ?? {}),
            event.occurred_at ?? null,
          ],
        );

        if (inserted.rows.length > 0) {
          accepted++;
        } else {
          duplicates++;
        }
        processedKeys.push(event.idempotency_key.trim());
      }
    });

    return ok({
      rede_id: loja.rede_id,
      loja_id: loja.id,
      accepted,
      duplicates,
      rejected,
      processed_keys: processedKeys,
    });
  }

  async listMaisProcuradosSemLocalizacao(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<
    Result<
      { loja_id: string; demandas: DemandaSemLocalizacaoRecord[] },
      DemandasDomainError
    >
  > {
    const auth = await authorizeLojaAccess(this.database, principal, lojaId);
    if (!auth.success) {
      return err(auth.error);
    }

    const res = await this.database.query<DemandaSqlRow>(
      `SELECT p.id AS produto_id,
              p.codigo_interno,
              p.nome,
              p.marca,
              p.categoria,
              COUNT(*) FILTER (WHERE oe.tipo = 'avisar_loja_mapear')::int AS avisar_loja_count,
              COUNT(*) FILTER (WHERE oe.tipo = 'busca_sem_alocacao')::int AS busca_sem_alocacao_count,
              COUNT(*)::int AS total_demandas,
              MAX(oe.occurred_at) AS ultima_demanda_em
         FROM outbox_eventos oe
         JOIN lojas l ON l.id = oe.loja_id
         JOIN produtos p ON p.id = oe.produto_id AND p.rede_id = l.rede_id
         LEFT JOIN loja_produtos lp
           ON lp.loja_id = l.id AND lp.produto_id = p.id
         LEFT JOIN plantas pl
           ON pl.loja_id = l.id AND pl.ativa = TRUE
        WHERE oe.loja_id = $1
          AND oe.tipo IN ('avisar_loja_mapear', 'busca_sem_alocacao')
          AND COALESCE(lp.disponivel, p.disponivel) = TRUE
          AND NOT EXISTS (
            SELECT 1
              FROM alocacoes a
             WHERE a.planta_id = pl.id
               AND a.produto_id = p.id
          )
        GROUP BY p.id, p.codigo_interno, p.nome, p.marca, p.categoria
        ORDER BY avisar_loja_count DESC,
                 total_demandas DESC,
                 ultima_demanda_em DESC,
                 p.nome ASC`,
      [lojaId],
    );

    return ok({
      loja_id: lojaId,
      demandas: res.rows.map((row) => ({
        produto_id: row.produto_id,
        codigo_interno: row.codigo_interno,
        nome: row.nome,
        marca: row.marca,
        categoria: row.categoria,
        avisar_loja_count: row.avisar_loja_count,
        busca_sem_alocacao_count: row.busca_sem_alocacao_count,
        total_demandas: row.total_demandas,
        ultima_demanda_em: row.ultima_demanda_em.toISOString(),
      })),
    });
  }
}
