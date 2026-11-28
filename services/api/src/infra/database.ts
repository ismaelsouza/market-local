import { Pool } from "pg";
import { err, ok, type Result } from "../types/result.js";

export interface DatabaseHealthChecker {
  ping(): Promise<Result<void, string>>;
  close(): Promise<void>;
}

export class PostgresDatabase implements DatabaseHealthChecker {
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

  async close(): Promise<void> {
    await this.pool.end();
  }
}
