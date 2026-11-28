import { Pool, type PoolClient, type QueryResult, type QueryResultRow } from "pg";
import { err, ok, type Result } from "../types/result.js";

export interface DatabaseHealthChecker {
  ping(): Promise<Result<void, string>>;
  close(): Promise<void>;
}

export interface SqlExecutor {
  query<T extends QueryResultRow = QueryResultRow>(
    text: string,
    params?: readonly unknown[],
  ): Promise<QueryResult<T>>;
}

export interface DatabaseClient extends DatabaseHealthChecker, SqlExecutor {
  withTransaction<T>(fn: (tx: SqlExecutor) => Promise<T>): Promise<T>;
}

export function isPgUniqueViolation(error: unknown): boolean {
  return (
    typeof error === "object" &&
    error !== null &&
    "code" in error &&
    error.code === "23505"
  );
}

export function firstRowOrThrow<T>(rows: readonly T[], context: string): T {
  const first = rows[0];
  if (first === undefined) {
    throw new Error(`Expected row missing for ${context}`);
  }
  return first;
}

export class PostgresDatabase implements DatabaseClient {
  private readonly pool: Pool;

  constructor(connectionString: string) {
    this.pool = new Pool({
      connectionString,
      connectionTimeoutMillis: 2000,
    });
  }

  async ping(): Promise<Result<void, string>> {
    try {
      await this.pool.query("SELECT 1");
      return ok(undefined);
    } catch (error: unknown) {
      const message = error instanceof Error ? error.message : String(error);
      return err(message);
    }
  }

  async query<T extends QueryResultRow = QueryResultRow>(
    text: string,
    params: readonly unknown[] = [],
  ): Promise<QueryResult<T>> {
    return this.pool.query<T>(text, [...params]);
  }

  async withTransaction<T>(fn: (tx: SqlExecutor) => Promise<T>): Promise<T> {
    const client: PoolClient = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const executor: SqlExecutor = {
        query: <R extends QueryResultRow = QueryResultRow>(
          text: string,
          params: readonly unknown[] = [],
        ) => client.query<R>(text, [...params]),
      };
      const result = await fn(executor);
      await client.query("COMMIT");
      return result;
    } catch (error: unknown) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
  }

  async close(): Promise<void> {
    await this.pool.end();
  }
}
