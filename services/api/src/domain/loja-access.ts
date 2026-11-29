import type { SqlExecutor } from "../infra/database.js";
import { err, ok, type Result } from "../types/result.js";
import { ADMIN_ROLES, type AuthenticatedPrincipal } from "./roles.js";

export type AuthorizedLojaRow = {
  id: string;
  rede_id: string;
  codigo: string;
  nome: string;
  latitude: number | null;
  longitude: number | null;
  created_at: Date;
};

export type LojaAccessError = {
  statusCode: 403 | 404;
  message: string;
};

export async function authorizeLojaAccess(
  executor: SqlExecutor,
  principal: AuthenticatedPrincipal,
  lojaId: string,
): Promise<Result<AuthorizedLojaRow, LojaAccessError>> {
  if (principal.role === ADMIN_ROLES.ADMIN_PLATAFORMA || !principal.rede_id) {
    return err({
      statusCode: 403,
      message: "Admin da Plataforma nao acessa Lojas operacionais",
    });
  }

  const result = await executor.query<AuthorizedLojaRow>(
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
    const allowedRes = await executor.query<{ exists: boolean }>(
      `SELECT EXISTS (
         SELECT 1 FROM operador_lojas WHERE account_id = $1 AND loja_id = $2
       ) AS exists`,
      [principal.id, loja.id],
    );
    if (allowedRes.rows[0]?.exists !== true) {
      return err({
        statusCode: 403,
        message: "Operador da Loja nao vinculado a esta Loja",
      });
    }
  }

  return ok(loja);
}
