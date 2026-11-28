import { buildApp } from "./app.js";
import { parseEnv } from "./config/env.js";
import { PostgresDatabase } from "./infra/database.js";
import { S3ObjectStorage } from "./infra/object-storage.js";
import { stdoutJsonLogSink } from "./observability/logger.js";

async function start(): Promise<void> {
  const configResult = parseEnv(process.env);
  if (!configResult.success) {
    stdoutJsonLogSink({
      level: "error",
      time: new Date().toISOString(),
      request_id: "startup",
      rede_id: null,
      loja_id: null,
      method: "BOOT",
      url: "/",
      status_code: 500,
      latency_ms: 0,
    });
    process.stderr.write(`${configResult.error}\n`);
    process.exit(1);
  }

  const config = configResult.data;
  const database = new PostgresDatabase(config.databaseUrl);
  const objectStorage = new S3ObjectStorage(config.s3);
  const app = buildApp({ database, objectStorage });

  const shutdown = async () => {
    await app.close();
    await database.close();
    process.exit(0);
  };

  process.on("SIGINT", () => void shutdown());
  process.on("SIGTERM", () => void shutdown());

  await app.listen({ port: config.port, host: "0.0.0.0" });
}

void start();
