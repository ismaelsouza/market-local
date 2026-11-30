import { randomUUID } from "node:crypto";
import type { IncomingHttpHeaders } from "node:http";
import Fastify, { type FastifyInstance, type FastifyRequest } from "fastify";
import { AuthService } from "./auth/auth-service.js";
import type { JwtConfig } from "./auth/tokens.js";
import { AdminService } from "./domain/admin-service.js";
import { AlocacoesService } from "./domain/alocacoes-service.js";
import { CatalogoService } from "./domain/catalogo-service.js";
import { DemandasService } from "./domain/demandas-service.js";
import { PlantaService } from "./domain/planta-service.js";
import { PublicStoreService } from "./domain/public-store-service.js";
import { registerCors } from "./http/cors.js";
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

export type AppDependencies = {
  database: DatabaseClient;
  objectStorage: ObjectStorage;
  jwt: JwtConfig;
  corsOrigin?: string;
  logSink?: LogSink;
};

type RequestTraceMeta = {
  startNs: bigint;
  requestId: string;
  redeId: string | null;
  lojaId: string | null;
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
  const traces = new WeakMap<object, RequestTraceMeta>();

  registerCors(app, deps.corsOrigin ?? "*");

  app.addHook("onRequest", async (request, reply) => {
    const requestId =
      readHeaderString(request.headers, "x-request-id") ?? randomUUID();
    const redeId = readHeaderString(request.headers, "x-rede-id");
    const lojaId = readHeaderString(request.headers, "x-loja-id");

    traces.set(request, {
      startNs: process.hrtime.bigint(),
      requestId,
      redeId,
      lojaId,
    });
    reply.header("x-request-id", requestId);
  });

  app.addHook("onResponse", async (request, reply) => {
    const trace = traces.get(request);
    const requestId = trace?.requestId ?? randomUUID();
    const latencyMs = trace
      ? Number(process.hrtime.bigint() - trace.startNs) / 1_000_000
      : 0;

    logSink({
      level: reply.statusCode >= 500 ? "error" : "info",
      time: new Date().toISOString(),
      request_id: requestId,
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
    const statusCode = healthy ? 200 : 503;

    return reply.code(statusCode).send({
      status: healthy ? "ok" : "degraded",
      checks: {
        database: dbCheck.success ? "ok" : "error",
        object_storage: storageCheck.success ? "ok" : "error",
      },
    });
  });

  const setTraceContext = (
    request: FastifyRequest,
    redeId: string | null,
    lojaId?: string | null,
  ) => {
    const trace = traces.get(request);
    if (!trace) return;
    if (redeId !== null) {
      trace.redeId = redeId;
    }
    if (lojaId !== undefined) {
      trace.lojaId = lojaId;
    }
  };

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
  const withAuth = createAuthHandler(deps.jwt.secret, setTraceContext);

  registerAuthRoutes(app, authService, withAuth, setTraceContext);
  registerAdminRoutes(app, adminService, withAuth, setTraceContext);
  registerPlantaRoutes(app, plantaService, withAuth, setTraceContext);
  registerCatalogoRoutes(app, catalogoService, withAuth, setTraceContext);
  registerAlocacoesRoutes(app, alocacoesService, withAuth, setTraceContext);
  registerPublicStoreRoutes(app, publicStoreService, setTraceContext);
  registerDemandasRoutes(app, demandasService, withAuth, setTraceContext);

  return app;
}
