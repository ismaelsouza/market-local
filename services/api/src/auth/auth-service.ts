import { randomUUID } from "node:crypto";
import { ADMIN_ROLES, type AuthenticatedPrincipal, type AdminRole } from "../domain/roles.js";
import {
  firstRowOrThrow,
  type DatabaseClient,
  type SqlExecutor,
} from "../infra/database.js";
import { err, ok, type Result } from "../types/result.js";
import { hashPassword, verifyPassword } from "./password.js";
import {
  generateRefreshToken,
  hashRefreshToken,
  issueAccessToken,
  type JwtConfig,
} from "./tokens.js";

export type SessionPayload = {
  access_token: string;
  refresh_token: string;
  account: AuthenticatedPrincipal;
};

export type AuthError = {
  code: "unauthorized";
  message: string;
};

type AccountRow = {
  id: string;
  email: string;
  password_hash: string;
  role: AdminRole;
  rede_id: string | null;
};

type RefreshTokenRow = {
  id: string;
  account_id: string;
  family_id: string;
  expires_at: Date;
  revoked_at: Date | null;
};

async function loadLojaIds(
  executor: SqlExecutor,
  accountId: string,
): Promise<string[]> {
  const rows = await executor.query<{ loja_id: string }>(
    "SELECT loja_id FROM operador_lojas WHERE account_id = $1 ORDER BY loja_id",
    [accountId],
  );
  return rows.rows.map((row) => row.loja_id);
}

async function buildPrincipal(
  executor: SqlExecutor,
  row: AccountRow,
): Promise<AuthenticatedPrincipal> {
  const lojaIds = await loadLojaIds(executor, row.id);
  return {
    id: row.id,
    email: row.email,
    role: row.role,
    rede_id: row.rede_id,
    loja_ids: lojaIds,
  };
}

export class AuthService {
  constructor(
    private readonly database: DatabaseClient,
    private readonly jwtConfig: JwtConfig,
  ) {}

  private issueRefreshMaterial(): {
    rawToken: string;
    tokenHash: string;
    expiresAt: Date;
  } {
    const rawToken = generateRefreshToken();
    return {
      rawToken,
      tokenHash: hashRefreshToken(rawToken),
      expiresAt: new Date(Date.now() + this.jwtConfig.refreshTtlSeconds * 1000),
    };
  }

  async ensureBootstrapPlatformAdmin(
    rawEmail: string,
    plainPassword: string,
  ): Promise<void> {
    const email = rawEmail.trim().toLowerCase();
    const passwordHash = await hashPassword(plainPassword);
    await this.database.query(
      `INSERT INTO admin_accounts (email, password_hash, role, rede_id)
       VALUES ($1, $2, $3, NULL)
       ON CONFLICT (email) DO NOTHING`,
      [email, passwordHash, ADMIN_ROLES.ADMIN_PLATAFORMA],
    );
  }

  async getPrincipalById(
    accountId: string,
  ): Promise<AuthenticatedPrincipal | null> {
    const accountRes = await this.database.query<AccountRow>(
      `SELECT id, email, password_hash, role, rede_id
       FROM admin_accounts
       WHERE id = $1`,
      [accountId],
    );
    const accountRow = accountRes.rows[0];
    if (!accountRow) {
      return null;
    }
    return buildPrincipal(this.database, accountRow);
  }

  async login(
    rawEmail: string,
    plainPassword: string,
  ): Promise<Result<SessionPayload, AuthError>> {
    const email = rawEmail.trim().toLowerCase();
    const accountResult = await this.database.query<AccountRow>(
      `SELECT id, email, password_hash, role, rede_id
       FROM admin_accounts
       WHERE email = $1`,
      [email],
    );

    const accountRow = accountResult.rows[0];
    if (!accountRow) {
      return err({ code: "unauthorized", message: "Credenciais invalidas" });
    }

    const passwordMatches = await verifyPassword(
      plainPassword,
      accountRow.password_hash,
    );
    if (!passwordMatches) {
      return err({ code: "unauthorized", message: "Credenciais invalidas" });
    }

    const refreshMaterial = this.issueRefreshMaterial();
    const familyId = randomUUID();

    const principal = await this.database.withTransaction(async (tx) => {
      await tx.query(
        `INSERT INTO refresh_tokens (account_id, token_hash, family_id, expires_at)
         VALUES ($1, $2, $3, $4)`,
        [
          accountRow.id,
          refreshMaterial.tokenHash,
          familyId,
          refreshMaterial.expiresAt,
        ],
      );
      return buildPrincipal(tx, accountRow);
    });

    const accessToken = await issueAccessToken(principal, this.jwtConfig);
    return ok({
      access_token: accessToken,
      refresh_token: refreshMaterial.rawToken,
      account: principal,
    });
  }

  async refresh(
    rawRefreshToken: string,
  ): Promise<Result<SessionPayload, AuthError>> {
    const incomingHash = hashRefreshToken(rawRefreshToken);

    const outcome = await this.database.withTransaction(async (tx) => {
      const tokenRes = await tx.query<RefreshTokenRow>(
        `SELECT id, account_id, family_id, expires_at, revoked_at
         FROM refresh_tokens
         WHERE token_hash = $1
         FOR UPDATE`,
        [incomingHash],
      );

      const existing = tokenRes.rows[0];
      if (!existing) {
        return err<AuthError>({
          code: "unauthorized",
          message: "Refresh token invalido",
        });
      }

      if (existing.revoked_at !== null) {
        await tx.query(
          `UPDATE refresh_tokens
           SET revoked_at = COALESCE(revoked_at, now())
           WHERE family_id = $1`,
          [existing.family_id],
        );
        return err<AuthError>({
          code: "unauthorized",
          message: "Sessao revogada por reutilizacao de token",
        });
      }

      if (existing.expires_at.getTime() <= Date.now()) {
        return err<AuthError>({
          code: "unauthorized",
          message: "Refresh token expirado",
        });
      }

      const accountRes = await tx.query<AccountRow>(
        `SELECT id, email, password_hash, role, rede_id
         FROM admin_accounts
         WHERE id = $1`,
        [existing.account_id],
      );
      const accountRow = accountRes.rows[0];
      if (!accountRow) {
        return err<AuthError>({
          code: "unauthorized",
          message: "Conta nao encontrada",
        });
      }

      const nextRefresh = this.issueRefreshMaterial();

      const inserted = await tx.query<{ id: string }>(
        `INSERT INTO refresh_tokens (account_id, token_hash, family_id, expires_at)
         VALUES ($1, $2, $3, $4)
         RETURNING id`,
        [
          accountRow.id,
          nextRefresh.tokenHash,
          existing.family_id,
          nextRefresh.expiresAt,
        ],
      );
      const nextTokenId = firstRowOrThrow(inserted.rows, "refresh_tokens insert").id;

      await tx.query(
        `UPDATE refresh_tokens
         SET revoked_at = now(), replaced_by_id = $2
         WHERE id = $1`,
        [existing.id, nextTokenId],
      );

      const principal = await buildPrincipal(tx, accountRow);
      return ok({ principal, nextRawRefresh: nextRefresh.rawToken });
    });

    if (!outcome.success) {
      return outcome;
    }

    const accessToken = await issueAccessToken(
      outcome.data.principal,
      this.jwtConfig,
    );
    return ok({
      access_token: accessToken,
      refresh_token: outcome.data.nextRawRefresh,
      account: outcome.data.principal,
    });
  }

  async logout(rawRefreshToken: string): Promise<void> {
    const tokenHash = hashRefreshToken(rawRefreshToken);
    await this.database.query(
      `UPDATE refresh_tokens
       SET revoked_at = COALESCE(revoked_at, now())
       WHERE token_hash = $1`,
      [tokenHash],
    );
  }
}
