import { gzipSync } from "node:zlib";
import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import * as v from "valibot";
import type {
  PublicStoreError,
  PublicStoreService,
} from "../domain/public-store-service.js";
import type { Result } from "../types/result.js";
import type { TraceContextUpdater } from "./auth-routes.js";

const UuidSchema = v.pipe(v.string(), v.uuid());
const FotoVariantSchema = v.picklist(["original", "miniatura"]);

const ListStoresQuerySchema = v.object({
  lat: v.optional(
    v.pipe(
      v.string(),
      v.transform((raw) => Number.parseFloat(raw)),
      v.finite("lat invalida"),
      v.minValue(-90),
      v.maxValue(90),
    ),
  ),
  lon: v.optional(
    v.pipe(
      v.string(),
      v.transform((raw) => Number.parseFloat(raw)),
      v.finite("lon invalida"),
      v.minValue(-180),
      v.maxValue(180),
    ),
  ),
  q: v.optional(v.string()),
});

function acceptsGzip(request: FastifyRequest): boolean {
  const header = request.headers["accept-encoding"];
  if (typeof header === "string") {
    return header.toLowerCase().includes("gzip");
  }
  return false;
}

function sendPossiblyGzippedJson(
  request: FastifyRequest,
  reply: FastifyReply,
  payload: unknown,
): FastifyReply {
  reply.header("Vary", "Accept-Encoding");
  if (acceptsGzip(request)) {
    const compressed = gzipSync(Buffer.from(JSON.stringify(payload), "utf8"));
    return reply
      .code(200)
      .header("Content-Type", "application/json; charset=utf-8")
      .header("Content-Encoding", "gzip")
      .send(compressed);
  }
  return reply.code(200).send(payload);
}

function sendPublicError(
  reply: FastifyReply,
  error: PublicStoreError,
): FastifyReply {
  return reply.code(error.statusCode).send({ error: error.message });
}

function sendResultOrError<T>(
  reply: FastifyReply,
  result: Result<T, PublicStoreError>,
): FastifyReply {
  if (!result.success) {
    return sendPublicError(reply, result.error);
  }
  return reply.code(200).send(result.data);
}

export function registerPublicStoreRoutes(
  app: FastifyInstance,
  publicStoreService: PublicStoreService,
  setTraceContext: TraceContextUpdater,
): void {
  app.get<{ Querystring: { lat?: string; lon?: string; q?: string } }>(
    "/stores",
    async (request, reply) => {
      const parsed = v.safeParse(ListStoresQuerySchema, request.query);
      if (!parsed.success) {
        return reply
          .code(400)
          .send({ error: "Parametros de consulta de Lojas invalidos." });
      }
      const { lat, lon, q } = parsed.output;
      if ((lat !== undefined) !== (lon !== undefined)) {
        return reply
          .code(400)
          .send({ error: "Informe lat e lon juntos para ordenar por proximidade." });
      }
      const stores = await publicStoreService.listStores({
        lat,
        lon,
        query: q,
      });
      return reply.code(200).send({ stores });
    },
  );

  app.get<{ Params: { lojaId: string } }>(
    "/stores/:lojaId/manifest",
    async (request, reply) => {
      const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
      if (!lojaIdParsed.success) {
        return reply.code(400).send({ error: "lojaId invalido" });
      }
      const result = await publicStoreService.getManifest(lojaIdParsed.output);
      if (result.success) {
        setTraceContext(request, result.data.rede_id, result.data.loja_id);
      }
      return sendResultOrError(reply, result);
    },
  );

  app.get<{ Params: { lojaId: string } }>(
    "/stores/:lojaId/planta",
    async (request, reply) => {
      const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
      if (!lojaIdParsed.success) {
        return reply.code(400).send({ error: "lojaId invalido" });
      }
      const result = await publicStoreService.getPlantaSnapshot(
        lojaIdParsed.output,
      );
      if (!result.success) {
        return sendPublicError(reply, result.error);
      }
      setTraceContext(request, result.data.rede_id, result.data.loja_id);
      return sendPossiblyGzippedJson(request, reply, result.data);
    },
  );

  app.get<{ Params: { lojaId: string } }>(
    "/stores/:lojaId/catalogo",
    async (request, reply) => {
      const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
      if (!lojaIdParsed.success) {
        return reply.code(400).send({ error: "lojaId invalido" });
      }
      const result = await publicStoreService.getCatalogoSnapshot(
        lojaIdParsed.output,
      );
      if (!result.success) {
        return sendPublicError(reply, result.error);
      }
      setTraceContext(request, result.data.rede_id, result.data.loja_id);
      return sendPossiblyGzippedJson(request, reply, result.data);
    },
  );

  app.get<{
    Params: { lojaId: string; produtoId: string; variant: string };
  }>(
    "/stores/:lojaId/produtos/:produtoId/foto/:variant",
    async (request, reply) => {
      const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
      const prodIdParsed = v.safeParse(UuidSchema, request.params.produtoId);
      if (!lojaIdParsed.success || !prodIdParsed.success) {
        return reply
          .code(400)
          .send({ error: "lojaId ou produtoId invalido" });
      }
      const variantParsed = v.safeParse(
        FotoVariantSchema,
        request.params.variant,
      );
      if (!variantParsed.success) {
        return reply.code(400).send({ error: "Variante de foto invalida" });
      }
      const result = await publicStoreService.downloadPublicFoto(
        lojaIdParsed.output,
        prodIdParsed.output,
        variantParsed.output,
      );
      if (!result.success) {
        return sendPublicError(reply, result.error);
      }
      setTraceContext(request, result.data.redeId, lojaIdParsed.output);
      return reply
        .code(200)
        .header("Content-Type", result.data.contentType)
        .header("Cache-Control", "public, max-age=86400")
        .send(Buffer.from(result.data.body));
    },
  );
}
