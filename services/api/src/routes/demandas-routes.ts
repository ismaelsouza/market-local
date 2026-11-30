import type { FastifyInstance } from "fastify";
import * as v from "valibot";
import type { DemandasService } from "../domain/demandas-service.js";
import type { AuthHandler, TraceContextUpdater } from "./auth-routes.js";

const UuidSchema = v.pipe(v.string(), v.uuid());
const NonEmptyTextSchema = v.pipe(v.string(), v.trim(), v.minLength(1));

const OutboxEventSchema = v.object({
  idempotency_key: NonEmptyTextSchema,
  tipo: v.picklist([
    "avisar_loja_mapear",
    "chegada_confirmada",
    "busca_sem_alocacao",
    "navegacao_iniciada",
    "recalibracao_ou_perda_tracking",
  ]),
  produto_id: v.optional(v.nullable(UuidSchema)),
  termo_busca: v.optional(v.nullable(v.string())),
  payload: v.optional(v.record(v.string(), v.unknown())),
  occurred_at: v.optional(v.nullable(v.pipe(v.string(), v.isoTimestamp()))),
});

const IngestBatchBodySchema = v.object({
  events: v.pipe(v.array(OutboxEventSchema), v.maxLength(100)),
});

export function registerDemandasRoutes(
  app: FastifyInstance,
  demandasService: DemandasService,
  withAuth: AuthHandler,
  setTraceContext: TraceContextUpdater,
): void {
  app.post<{ Params: { lojaId: string } }>(
    "/stores/:lojaId/events",
    async (request, reply) => {
      const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
      if (!lojaIdParsed.success) {
        return reply.code(400).send({ error: "lojaId invalido" });
      }
      const bodyParsed = v.safeParse(IngestBatchBodySchema, request.body);
      if (!bodyParsed.success) {
        return reply
          .code(400)
          .send({ error: "Lote de eventos outbox invalido." });
      }

      const result = await demandasService.ingestOutboxBatch(
        lojaIdParsed.output,
        bodyParsed.output.events,
      );
      if (!result.success) {
        return reply
          .code(result.error.statusCode)
          .send({ error: result.error.message });
      }
      setTraceContext(request, result.data.rede_id, result.data.loja_id);
      return reply.code(200).send({
        accepted: result.data.accepted,
        duplicates: result.data.duplicates,
        rejected: result.data.rejected,
        processed_keys: result.data.processed_keys,
      });
    },
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/demandas/sem-localizacao",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        const result = await demandasService.listMaisProcuradosSemLocalizacao(
          principal,
          lojaIdParsed.output,
        );
        if (!result.success) {
          return reply
            .code(result.error.statusCode)
            .send({ error: result.error.message });
        }
        return reply.code(200).send(result.data);
      }),
  );
}
