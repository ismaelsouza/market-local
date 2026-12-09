import { randomUUID } from "node:crypto";
import type { IncomingHttpHeaders } from "node:http";
import Fastify, { type FastifyInstance } from "fastify";
import { AuthService } from "./auth/auth-service.js";
import type { JwtConfig } from "./auth/tokens.js";
import { AdminService } from "./domain/admin-service.js";
import { AlocacoesService } from "./domain/alocacoes-service.js";
import { CatalogoService } from "./domain/catalogo-service.js";
import { DemandasService } from "./domain/demandas-service.js";
import { PlantaService } from "./domain/planta-service.js";
import { PublicStoreService } from "./domain/public-store-service.js";
import type { DatabaseClient } from "./infra/database.js";
import type { ObjectStorage } from "./infra/object-storage.js";
import { stdoutJsonLogSink, type LogSink } from "./observability/logger.js";
import { registerAdminRoutes } from "./routes/admin-routes.js";
import { registerAlocacoesRoutes } from "./routes/alocacoes-routes.js";
import {
  createAuthHandler,
  registerAuthRoutes,
} from "./routes/auth-routes.js";
import { registerCatalogoRoutes } from "./routes/catalogo-routes.js";
import { registerDemandasRoutes } from "./routes/demandas-routes.js";
import { registerPlantaRoutes } from "./routes/planta-routes.js";
import { registerPublicStoreRoutes } from "./routes/public-store-routes.js";

type AppDependencies = {
  database: DatabaseClient;
  objectStorage: ObjectStorage;
  jwt: JwtConfig;
  corsOrigin?: string;
  logSink?: LogSink;
};

function readHeaderString(
  headers: IncomingHttpHeaders,
  name: string,
): string | null {
  const raw = headers[name];
  if (typeof raw === "string") {
    const trimmed = raw.trim();
    return trimmed.length > 0 ? trimmed : null;
  }
  if (Array.isArray(raw) && raw.length > 0 && typeof raw[0] === "string") {
    const trimmed = raw[0].trim();
    return trimmed.length > 0 ? trimmed : null;
  }
  return null;
}

export function buildApp(deps: AppDependencies): FastifyInstance {
  const app = Fastify({ logger: false });
  const logSink = deps.logSink ?? stdoutJsonLogSink;
  const corsOrigin = deps.corsOrigin ?? "*";

  app.decorateRequest("traceMeta", null);

  app.addHook("onRequest", async (request, reply) => {
    reply.header("access-control-allow-origin", corsOrigin);
    reply.header(
      "access-control-allow-methods",
      "GET, POST, PUT, PATCH, DELETE, OPTIONS",
    );
    reply.header(
      "access-control-allow-headers",
      "Content-Type, Authorization, X-Request-Id, X-Rede-Id, X-Loja-Id",
    );
    if (request.method === "OPTIONS") {
      return reply.code(204).send();
    }

    const requestId =
      readHeaderString(request.headers, "x-request-id") ?? randomUUID();
    request.traceMeta = {
      startNs: process.hrtime.bigint(),
      requestId,
      redeId: readHeaderString(request.headers, "x-rede-id"),
      lojaId: readHeaderString(request.headers, "x-loja-id"),
    };
    reply.header("x-request-id", requestId);
  });

  app.addHook("onResponse", async (request, reply) => {
    const trace = request.traceMeta;
    const latencyMs = trace
      ? Number(process.hrtime.bigint() - trace.startNs) / 1_000_000
      : 0;

    logSink({
      level: reply.statusCode >= 500 ? "error" : "info",
      time: new Date().toISOString(),
      request_id: trace?.requestId ?? randomUUID(),
      rede_id: trace?.redeId ?? null,
      loja_id: trace?.lojaId ?? null,
      method: request.method,
      url: request.url,
      status_code: reply.statusCode,
      latency_ms: Math.round(latencyMs * 100) / 100,
    });
  });

  app.get("/health", async (_request, reply) => {
    const [dbCheck, storageCheck] = await Promise.all([
      deps.database.ping(),
      deps.objectStorage.checkBucket(),
    ]);

    const healthy = dbCheck.success && storageCheck.success;
    return reply.code(healthy ? 200 : 503).send({
      status: healthy ? "ok" : "degraded",
      checks: {
        database: dbCheck.success ? "ok" : "error",
        object_storage: storageCheck.success ? "ok" : "error",
      },
    });
  });

  const authService = new AuthService(deps.database, deps.jwt);
  const adminService = new AdminService(deps.database);
  const plantaService = new PlantaService(deps.database, deps.objectStorage);
  const catalogoService = new CatalogoService(
    deps.database,
    deps.objectStorage,
  );
  const alocacoesService = new AlocacoesService(deps.database);
  const publicStoreService = new PublicStoreService(
    deps.database,
    deps.objectStorage,
  );
  const demandasService = new DemandasService(deps.database);
  const withAuth = createAuthHandler(deps.jwt.secret);

  registerAuthRoutes(app, authService, withAuth);
  registerAdminRoutes(app, adminService, withAuth);
  registerPlantaRoutes(app, plantaService, withAuth);
  registerCatalogoRoutes(app, catalogoService, withAuth);
  registerAlocacoesRoutes(app, alocacoesService, withAuth);
  registerPublicStoreRoutes(app, publicStoreService);
  registerDemandasRoutes(app, demandasService, withAuth);

  return app;
}
