import type { FastifyInstance, FastifyReply } from "fastify";
import * as v from "valibot";
import {
  PlantaDocumentSchema,
  ReferenciaFundoSchema,
} from "../domain/planta-engine.js";
import type {
  PlantaDomainError,
  PlantaService,
} from "../domain/planta-service.js";
import type { Result } from "../types/result.js";
import type { AuthHandler, TraceContextUpdater } from "./auth-routes.js";

const UuidSchema = v.pipe(v.string(), v.uuid());
const NonEmptyIdSchema = v.pipe(v.string(), v.trim(), v.minLength(1));
const PositiveIntParamSchema = v.pipe(
  v.string(),
  v.regex(/^[1-9]\d*$/, "versao invalida"),
  v.transform((raw) => Number.parseInt(raw, 10)),
  v.safeInteger("versao invalida"),
  v.minValue(1, "versao invalida"),
);

const SaveDraftBodySchema = v.object({
  nome: v.optional(v.pipe(v.string(), v.trim(), v.minLength(1))),
  andar: v.optional(v.pipe(v.number(), v.integer())),
  rascunho: PlantaDocumentSchema,
  referencia_fundo: v.optional(v.nullable(ReferenciaFundoSchema)),
  confirmar_remocao_posicoes: v.optional(v.boolean()),
});

const ImpactBodySchema = v.object({
  posicao_ids: v.array(v.pipe(v.string(), v.trim(), v.minLength(1))),
});

const UploadReferenceBodySchema = v.object({
  file_name: v.pipe(v.string(), v.trim(), v.minLength(1)),
  content_type: v.pipe(v.string(), v.trim(), v.minLength(1)),
  content_base64: v.pipe(v.string(), v.minLength(1)),
});

const AnchorsPdfQuerySchema = v.object({
  anchor_ids: v.optional(v.string()),
});

function sendPlantaResult<T>(
  reply: FastifyReply,
  result: Result<T, PlantaDomainError>,
  successStatus: 200 | 201,
) {
  if (!result.success) {
    return reply.code(result.error.statusCode).send({
      error: result.error.message,
      ...(result.error.code ? { code: result.error.code } : {}),
      ...(result.error.impacted_produtos_count !== undefined
        ? { impacted_produtos_count: result.error.impacted_produtos_count }
        : {}),
      ...(result.error.removed_posicao_ids
        ? { removed_posicao_ids: result.error.removed_posicao_ids }
        : {}),
      ...(result.error.validation
        ? { validation: result.error.validation }
        : {}),
    });
  }
  return reply.code(successStatus).send(result.data);
}

export function registerPlantaRoutes(
  app: FastifyInstance,
  plantaService: PlantaService,
  withAuth: AuthHandler,
  setTraceContext: TraceContextUpdater,
): void {
  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendPlantaResult(
          reply,
          await plantaService.getActivePlanta(principal, lojaIdParsed.output),
          200,
        );
      }),
  );

  app.put<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/rascunho",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        const bodyParsed = v.safeParse(SaveDraftBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Dados de rascunho da Planta invalidos" });
        }

        return sendPlantaResult(
          reply,
          await plantaService.saveDraft(
            principal,
            lojaIdParsed.output,
            bodyParsed.output,
          ),
          200,
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/posicoes/impacto",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        const bodyParsed = v.safeParse(ImpactBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Lista de Posicaos invalida" });
        }

        return sendPlantaResult(
          reply,
          await plantaService.checkPosicoesRemovalImpact(
            principal,
            lojaIdParsed.output,
            bodyParsed.output.posicao_ids,
          ),
          200,
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/referencia-fundo",
    { bodyLimit: 16 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        const bodyParsed = v.safeParse(UploadReferenceBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Payload de referencia de fundo invalido" });
        }

        return sendPlantaResult(
          reply,
          await plantaService.uploadReferenceBackground(
            principal,
            lojaIdParsed.output,
            bodyParsed.output,
          ),
          201,
        );
      }),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/referencia-fundo",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        const result = await plantaService.getReferenceBackground(
          principal,
          lojaIdParsed.output,
        );
        if (!result.success) {
          return reply
            .code(result.error.statusCode)
            .send({ error: result.error.message });
        }

        return reply
          .code(200)
          .header("content-type", result.data.contentType)
          .send(Buffer.from(result.data.body));
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/publicar",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        return sendPlantaResult(
          reply,
          await plantaService.publishPlanta(principal, lojaIdParsed.output),
          200,
        );
      }),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/versoes",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        return sendPlantaResult(
          reply,
          await plantaService.listVersions(principal, lojaIdParsed.output),
          200,
        );
      }),
  );

  app.post<{ Params: { lojaId: string; versao: string } }>(
    "/lojas/:lojaId/planta/rollback/:versao",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        const versaoParsed = v.safeParse(
          PositiveIntParamSchema,
          request.params.versao,
        );
        if (!versaoParsed.success) {
          return reply.code(400).send({ error: "versao invalida" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        return sendPlantaResult(
          reply,
          await plantaService.rollbackToVersion(
            principal,
            lojaIdParsed.output,
            versaoParsed.output,
          ),
          200,
        );
      }),
  );

  app.post<{ Params: { lojaId: string; anchorId: string } }>(
    "/lojas/:lojaId/planta/ancoras/:anchorId/desativar",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        const anchorIdParsed = v.safeParse(
          NonEmptyIdSchema,
          request.params.anchorId,
        );
        if (!anchorIdParsed.success) {
          return reply.code(400).send({ error: "anchorId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        return sendPlantaResult(
          reply,
          await plantaService.deactivateAnchor(
            principal,
            lojaIdParsed.output,
            anchorIdParsed.output,
          ),
          200,
        );
      }),
  );

  app.get<{
    Params: { lojaId: string };
    Querystring: { anchor_ids?: string };
  }>("/lojas/:lojaId/planta/ancoras/pdf", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
      if (!lojaIdParsed.success) {
        return reply.code(400).send({ error: "lojaId invalido" });
      }
      const queryParsed = v.safeParse(AnchorsPdfQuerySchema, request.query);
      if (!queryParsed.success) {
        return reply.code(400).send({ error: "Parametro anchor_ids invalido." });
      }
      setTraceContext(request, principal.rede_id, lojaIdParsed.output);

      const rawFilter =
        queryParsed.output.anchor_ids !== undefined
          ? queryParsed.output.anchor_ids
              .split(",")
              .map((s) => s.trim())
              .filter((s) => s.length > 0)
          : undefined;

      const result = await plantaService.generateAnchorsPdfForLoja(
        principal,
        lojaIdParsed.output,
        rawFilter,
      );
      if (!result.success) {
        return reply
          .code(result.error.statusCode)
          .send({ error: result.error.message });
      }

      return reply
        .code(200)
        .header("content-type", "application/pdf")
        .header(
          "content-disposition",
          `attachment; filename="ancoras-${lojaIdParsed.output}.pdf"`,
        )
        .send(Buffer.from(result.data));
    }),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/cartaz-entrada/pdf",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        const result = await plantaService.generateEntryPosterPdfForLoja(
          principal,
          lojaIdParsed.output,
        );
        if (!result.success) {
          return reply
            .code(result.error.statusCode)
            .send({ error: result.error.message });
        }

        return reply
          .code(200)
          .header("content-type", "application/pdf")
          .header(
            "content-disposition",
            `attachment; filename="cartaz-entrada-${lojaIdParsed.output}.pdf"`,
          )
          .send(Buffer.from(result.data));
      }),
  );
}
