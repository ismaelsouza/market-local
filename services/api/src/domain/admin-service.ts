import { hashPassword } from "../auth/password.js";
import {
  firstRowOrThrow,
  isPgUniqueViolation,
  type DatabaseClient,
  type SqlExecutor,
} from "../infra/database.js";
import { err, ok, type Result } from "../types/result.js";
import { ADMIN_ROLES, type AdminRole, type AuthenticatedPrincipal } from "./roles.js";

export type RedeRecord = {
  id: string;
  nome: string;
  slug: string;
  created_at: string;
};

export type LojaRecord = {
  id: string;
  rede_id: string;
  codigo: string;
  nome: string;
  latitude: number | null;
  longitude: number | null;
  created_at: string;
};

export type AdminAccountRecord = {
  id: string;
  email: string;
  role: AdminRole;
  rede_id: string | null;
  loja_ids: string[];
};

export type DomainError = {
  statusCode: 400 | 403 | 404 | 409;
  message: string;
};

type RedeRow = {
  id: string;
  nome: string;
  slug: string;
  created_at: Date;
};

type LojaRow = {
  id: string;
  rede_id: string;
  codigo: string;
  nome: string;
  latitude: number | null;
  longitude: number | null;
  created_at: Date;
};

type AccountRow = {
  id: string;
  email: string;
  role: AdminRole;
  rede_id: string | null;
};

function toRedeRecord(row: RedeRow): RedeRecord {
  return {
    id: row.id,
    nome: row.nome,
    slug: row.slug,
    created_at: row.created_at.toISOString(),
  };
}

function toLojaRecord(row: LojaRow): LojaRecord {
  return {
    id: row.id,
    rede_id: row.rede_id,
    codigo: row.codigo,
    nome: row.nome,
    latitude: row.latitude,
    longitude: row.longitude,
    created_at: row.created_at.toISOString(),
  };
}

async function hasOperadorLojaAccess(
  executor: SqlExecutor,
  accountId: string,
  lojaId: string,
): Promise<boolean> {
  const res = await executor.query<{ exists: boolean }>(
    `SELECT EXISTS (
       SELECT 1 FROM operador_lojas WHERE account_id = $1 AND loja_id = $2
     ) AS exists`,
    [accountId, lojaId],
  );
  return res.rows[0]?.exists === true;
}

async function validateOwnedLojas(
  tx: SqlExecutor,
  redeId: string,
  uniqueLojaIds: readonly string[],
): Promise<Result<void, DomainError>> {
  const lojasRes = await tx.query<{ id: string; rede_id: string }>(
    "SELECT id, rede_id FROM lojas WHERE id = ANY($1::uuid[])",
    [uniqueLojaIds],
  );

  if (lojasRes.rows.some((row) => row.rede_id !== redeId)) {
    return err({
      statusCode: 403,
      message: "Nao e permitido vincular Operador a Loja de outra Rede",
    });
  }

  if (lojasRes.rows.length !== uniqueLojaIds.length) {
    return err({
      statusCode: 400,
      message: "Uma ou mais Lojas informadas nao existem",
    });
  }

  return ok(undefined);
}

async function insertOperadorLojas(
  tx: SqlExecutor,
  accountId: string,
  lojaIds: readonly string[],
): Promise<void> {
  for (const lojaId of lojaIds) {
    await tx.query(
      `INSERT INTO operador_lojas (account_id, loja_id)
       VALUES ($1, $2)`,
      [accountId, lojaId],
    );
  }
}

export class AdminService {
  constructor(private readonly database: DatabaseClient) {}

  async createRede(
    principal: AuthenticatedPrincipal,
    input: { nome: string; slug: string },
  ): Promise<Result<RedeRecord, DomainError>> {
    if (principal.role !== ADMIN_ROLES.ADMIN_PLATAFORMA) {
      return err({
        statusCode: 403,
        message: "Apenas Admin da Plataforma pode criar Redes",
      });
    }

    try {
      const result = await this.database.query<RedeRow>(
        `INSERT INTO redes (nome, slug)
         VALUES ($1, $2)
         RETURNING id, nome, slug, created_at`,
        [input.nome.trim(), input.slug.trim().toLowerCase()],
      );
      return ok(toRedeRecord(firstRowOrThrow(result.rows, "redes insert")));
    } catch (error: unknown) {
      if (isPgUniqueViolation(error)) {
        return err({ statusCode: 409, message: "Slug de Rede ja cadastrado" });
      }
      throw error;
    }
  }

  async listRedes(
    principal: AuthenticatedPrincipal,
  ): Promise<Result<RedeRecord[], DomainError>> {
    if (principal.role !== ADMIN_ROLES.ADMIN_PLATAFORMA) {
      return err({
        statusCode: 403,
        message: "Apenas Admin da Plataforma pode listar todas as Redes",
      });
    }

    const result = await this.database.query<RedeRow>(
      `SELECT id, nome, slug, created_at
       FROM redes
       ORDER BY created_at ASC, id ASC`,
    );
    return ok(result.rows.map(toRedeRecord));
  }

  async createRedeAdmin(
    principal: AuthenticatedPrincipal,
    redeId: string,
    input: { email: string; password: string },
  ): Promise<Result<AdminAccountRecord, DomainError>> {
    if (principal.role !== ADMIN_ROLES.ADMIN_PLATAFORMA) {
      return err({
        statusCode: 403,
        message: "Apenas Admin da Plataforma pode cadastrar Admin da Rede",
      });
    }

    const redeCheck = await this.database.query<{ id: string }>(
      "SELECT id FROM redes WHERE id = $1",
      [redeId],
    );
    if (!redeCheck.rows[0]) {
      return err({ statusCode: 404, message: "Rede nao encontrada" });
    }

    const passwordHash = await hashPassword(input.password);
    try {
      const inserted = await this.database.query<AccountRow>(
        `INSERT INTO admin_accounts (email, password_hash, role, rede_id)
         VALUES ($1, $2, $3, $4)
         RETURNING id, email, role, rede_id`,
        [
          input.email.trim().toLowerCase(),
          passwordHash,
          ADMIN_ROLES.ADMIN_REDE,
          redeId,
        ],
      );
      const row = firstRowOrThrow(inserted.rows, "admin_rede insert");
      return ok({
        id: row.id,
        email: row.email,
        role: row.role,
        rede_id: row.rede_id,
        loja_ids: [],
      });
    } catch (error: unknown) {
      if (isPgUniqueViolation(error)) {
        return err({ statusCode: 409, message: "E-mail ja cadastrado" });
      }
      throw error;
    }
  }

  async createLoja(
    principal: AuthenticatedPrincipal,
    input: {
      codigo: string;
      nome: string;
      latitude: number | null;
      longitude: number | null;
    },
  ): Promise<Result<LojaRecord, DomainError>> {
    if (principal.role !== ADMIN_ROLES.ADMIN_REDE || !principal.rede_id) {
      return err({
        statusCode: 403,
        message: "Apenas Admin da Rede pode cadastrar Lojas",
      });
    }

    try {
      const result = await this.database.query<LojaRow>(
        `INSERT INTO lojas (rede_id, codigo, nome, latitude, longitude)
         VALUES ($1, $2, $3, $4, $5)
         RETURNING id, rede_id, codigo, nome, latitude, longitude, created_at`,
        [
          principal.rede_id,
          input.codigo.trim(),
          input.nome.trim(),
          input.latitude,
          input.longitude,
        ],
      );
      return ok(toLojaRecord(firstRowOrThrow(result.rows, "lojas insert")));
    } catch (error: unknown) {
      if (isPgUniqueViolation(error)) {
        return err({
          statusCode: 409,
          message: "Codigo de Loja ja cadastrado nesta Rede",
        });
      }
      throw error;
    }
  }

  async listLojas(
    principal: AuthenticatedPrincipal,
  ): Promise<Result<LojaRecord[], DomainError>> {
    if (principal.role === ADMIN_ROLES.ADMIN_PLATAFORMA || !principal.rede_id) {
      return err({
        statusCode: 403,
        message: "Admin da Plataforma nao acessa Lojas operacionais",
      });
    }

    if (principal.role === ADMIN_ROLES.ADMIN_REDE) {
      const result = await this.database.query<LojaRow>(
        `SELECT id, rede_id, codigo, nome, latitude, longitude, created_at
         FROM lojas
         WHERE rede_id = $1
         ORDER BY created_at ASC, id ASC`,
        [principal.rede_id],
      );
      return ok(result.rows.map(toLojaRecord));
    }

    const result = await this.database.query<LojaRow>(
      `SELECT l.id, l.rede_id, l.codigo, l.nome, l.latitude, l.longitude, l.created_at
       FROM lojas l
       INNER JOIN operador_lojas ol ON ol.loja_id = l.id
       WHERE l.rede_id = $1 AND ol.account_id = $2
       ORDER BY l.created_at ASC, l.id ASC`,
      [principal.rede_id, principal.id],
    );
    return ok(result.rows.map(toLojaRecord));
  }

  async getLojaById(
    principal: AuthenticatedPrincipal,
    lojaId: string,
  ): Promise<Result<LojaRecord, DomainError>> {
    if (principal.role === ADMIN_ROLES.ADMIN_PLATAFORMA || !principal.rede_id) {
      return err({
        statusCode: 403,
        message: "Admin da Plataforma nao acessa Lojas operacionais",
      });
    }

    const result = await this.database.query<LojaRow>(
      `SELECT id, rede_id, codigo, nome, latitude, longitude, created_at
       FROM lojas
       WHERE id = $1`,
      [lojaId],
    );
    const loja = result.rows[0];
    if (!loja) {
      return err({ statusCode: 404, message: "Loja nao encontrada" });
    }

    if (loja.rede_id !== principal.rede_id) {
      return err({
        statusCode: 403,
        message: "Acesso negado a Loja de outra Rede",
      });
    }

    if (principal.role === ADMIN_ROLES.OPERADOR_LOJA) {
      const allowed = await hasOperadorLojaAccess(
        this.database,
        principal.id,
        loja.id,
      );
      if (!allowed) {
        return err({
          statusCode: 403,
          message: "Operador da Loja nao vinculado a esta Loja",
        });
      }
    }

    return ok(toLojaRecord(loja));
  }

  async createOperador(
    principal: AuthenticatedPrincipal,
    input: { email: string; password: string; loja_ids: string[] },
  ): Promise<Result<AdminAccountRecord, DomainError>> {
    if (principal.role !== ADMIN_ROLES.ADMIN_REDE || !principal.rede_id) {
      return err({
        statusCode: 403,
        message: "Apenas Admin da Rede pode cadastrar Operador da Loja",
      });
    }

    const uniqueLojaIds = [...new Set(input.loja_ids)];
    if (uniqueLojaIds.length === 0) {
      return err({
        statusCode: 400,
        message: "Informe ao menos uma Loja para vincular o Operador",
      });
    }

    const passwordHash = await hashPassword(input.password);
    const redeId = principal.rede_id;

    try {
      return await this.database.withTransaction(async (tx) => {
        const ownership = await validateOwnedLojas(tx, redeId, uniqueLojaIds);
        if (!ownership.success) {
          return ownership;
        }

        const inserted = await tx.query<AccountRow>(
          `INSERT INTO admin_accounts (email, password_hash, role, rede_id)
           VALUES ($1, $2, $3, $4)
           RETURNING id, email, role, rede_id`,
          [
            input.email.trim().toLowerCase(),
            passwordHash,
            ADMIN_ROLES.OPERADOR_LOJA,
            redeId,
          ],
        );

        const account = firstRowOrThrow(inserted.rows, "operador_loja insert");
        await insertOperadorLojas(tx, account.id, uniqueLojaIds);

        return ok({
          id: account.id,
          email: account.email,
          role: account.role,
          rede_id: account.rede_id,
          loja_ids: [...uniqueLojaIds].sort(),
        });
      });
    } catch (error: unknown) {
      if (isPgUniqueViolation(error)) {
        return err({ statusCode: 409, message: "E-mail ja cadastrado" });
      }
      throw error;
    }
  }

  async listOperadores(
    principal: AuthenticatedPrincipal,
  ): Promise<Result<AdminAccountRecord[], DomainError>> {
    if (principal.role !== ADMIN_ROLES.ADMIN_REDE || !principal.rede_id) {
      return err({
        statusCode: 403,
        message: "Apenas Admin da Rede pode listar Operadores da Loja",
      });
    }

    const result = await this.database.query<
      AccountRow & { loja_ids: string[] | null }
    >(
      `SELECT a.id, a.email, a.role, a.rede_id,
              COALESCE(
                array_agg(ol.loja_id ORDER BY ol.loja_id) FILTER (WHERE ol.loja_id IS NOT NULL),
                '{}'::uuid[]
              ) AS loja_ids
       FROM admin_accounts a
       LEFT JOIN operador_lojas ol ON ol.account_id = a.id
       WHERE a.rede_id = $1 AND a.role = $2
       GROUP BY a.id
       ORDER BY a.created_at ASC, a.id ASC`,
      [principal.rede_id, ADMIN_ROLES.OPERADOR_LOJA],
    );

    return ok(
      result.rows.map((row) => ({
        id: row.id,
        email: row.email,
        role: row.role,
        rede_id: row.rede_id,
        loja_ids: row.loja_ids ?? [],
      })),
    );
  }

  async reassignOperadorLojas(
    principal: AuthenticatedPrincipal,
    accountId: string,
    lojaIds: string[],
  ): Promise<Result<AdminAccountRecord, DomainError>> {
    if (principal.role !== ADMIN_ROLES.ADMIN_REDE || !principal.rede_id) {
      return err({
        statusCode: 403,
        message: "Apenas Admin da Rede pode atualizar Lojas de Operadores",
      });
    }

    const uniqueLojaIds = [...new Set(lojaIds)];
    if (uniqueLojaIds.length === 0) {
      return err({
        statusCode: 400,
        message: "Operador deve permanecer vinculado a pelo menos uma Loja",
      });
    }

    const redeId = principal.rede_id;

    return this.database.withTransaction(async (tx) => {
      const targetRes = await tx.query<AccountRow>(
        `SELECT id, email, role, rede_id
         FROM admin_accounts
         WHERE id = $1`,
        [accountId],
      );
      const target = targetRes.rows[0];
      if (!target || target.role !== ADMIN_ROLES.OPERADOR_LOJA) {
        return err<DomainError>({
          statusCode: 404,
          message: "Operador da Loja nao encontrado",
        });
      }

      if (target.rede_id !== redeId) {
        return err<DomainError>({
          statusCode: 403,
          message: "Nao e permitido alterar Operador de outra Rede",
        });
      }

      const ownership = await validateOwnedLojas(tx, redeId, uniqueLojaIds);
      if (!ownership.success) {
        return ownership;
      }

      await tx.query("DELETE FROM operador_lojas WHERE account_id = $1", [
        target.id,
      ]);
      await insertOperadorLojas(tx, target.id, uniqueLojaIds);

      return ok({
        id: target.id,
        email: target.email,
        role: target.role,
        rede_id: target.rede_id,
        loja_ids: [...uniqueLojaIds].sort(),
      });
    });
  }
}
