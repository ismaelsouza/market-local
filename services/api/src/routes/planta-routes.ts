import type { FastifyInstance } from "fastify";
import * as v from "valibot";
import {
  PlantaDocumentSchema,
  ReferenciaFundoSchema,
} from "../domain/planta-engine.js";
import type { PlantaService } from "../domain/planta-service.js";
import {
  NonEmptyTextSchema,
  parseUuidOrReply,
  PositiveIntParamSchema,
  sendHttpError,
  sendHttpResult,
  setTraceContext,
} from "../http/route-helpers.js";
import type { AuthHandler } from "./auth-routes.js";

const SaveDraftBodySchema = v.object({
  nome: v.optional(NonEmptyTextSchema),
  andar: v.optional(v.pipe(v.number(), v.integer())),
  rascunho: PlantaDocumentSchema,
  referencia_fundo: v.optional(v.nullable(ReferenciaFundoSchema)),
  confirmar_remocao_posicoes: v.optional(v.boolean()),
});

const ImpactBodySchema = v.object({
  posicao_ids: v.array(NonEmptyTextSchema),
});

const UploadReferenceBodySchema = v.object({
  file_name: NonEmptyTextSchema,
  content_type: NonEmptyTextSchema,
  content_base64: v.pipe(v.string(), v.minLength(1)),
});

const AnchorsPdfQuerySchema = v.object({
  anchor_ids: v.optional(v.string()),
});

export function registerPlantaRoutes(
  app: FastifyInstance,
  plantaService: PlantaService,
  withAuth: AuthHandler,
): void {
  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);
        return sendHttpResult(
          reply,
          await plantaService.getActivePlanta(principal, lojaId),
        );
      }),
  );

  app.put<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/rascunho",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        const bodyParsed = v.safeParse(SaveDraftBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Dados de rascunho da Planta invalidos" });
        }

        return sendHttpResult(
          reply,
          await plantaService.saveDraft(principal, lojaId, bodyParsed.output),
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/posicoes/impacto",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        const bodyParsed = v.safeParse(ImpactBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Lista de Posicoes invalida" });
        }

        return sendHttpResult(
          reply,
          await plantaService.checkPosicoesRemovalImpact(
            principal,
            lojaId,
            bodyParsed.output.posicao_ids,
          ),
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/referencia-fundo",
    { bodyLimit: 16 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        const bodyParsed = v.safeParse(UploadReferenceBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Payload de referencia de fundo invalido" });
        }

        return sendHttpResult(
          reply,
          await plantaService.uploadReferenceBackground(
            principal,
            lojaId,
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
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        const result = await plantaService.getReferenceBackground(principal, lojaId);
        if (!result.success) {
          return sendHttpError(reply, result.error);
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
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        return sendHttpResult(
          reply,
          await plantaService.publishPlanta(principal, lojaId),
        );
      }),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/planta/versoes",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        return sendHttpResult(
          reply,
          await plantaService.listVersions(principal, lojaId),
        );
      }),
  );

  app.post<{ Params: { lojaId: string; versao: string } }>(
    "/lojas/:lojaId/planta/rollback/:versao",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        const versaoParsed = v.safeParse(PositiveIntParamSchema, request.params.versao);
        if (!versaoParsed.success) {
          return reply.code(400).send({ error: "versao invalida" });
        }
        setTraceContext(request, principal.rede_id, lojaId);

        return sendHttpResult(
          reply,
          await plantaService.rollbackToVersion(principal, lojaId, versaoParsed.output),
        );
      }),
  );

  app.post<{ Params: { lojaId: string; anchorId: string } }>(
    "/lojas/:lojaId/planta/ancoras/:anchorId/desativar",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        const anchorIdParsed = v.safeParse(NonEmptyTextSchema, request.params.anchorId);
        if (!anchorIdParsed.success) {
          return reply.code(400).send({ error: "anchorId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaId);

        return sendHttpResult(
          reply,
          await plantaService.deactivateAnchor(
            principal,
            lojaId,
            anchorIdParsed.output,
          ),
        );
      }),
  );

  app.get<{
    Params: { lojaId: string };
    Querystring: { anchor_ids?: string };
  }>("/lojas/:lojaId/planta/ancoras/pdf", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const lojaId = parseUuidOrReply(reply, request.params.lojaId);
      if (!lojaId) return reply;
      const queryParsed = v.safeParse(AnchorsPdfQuerySchema, request.query);
      if (!queryParsed.success) {
        return reply.code(400).send({ error: "Parametro anchor_ids invalido." });
      }
      setTraceContext(request, principal.rede_id, lojaId);

      const rawFilter =
        queryParsed.output.anchor_ids !== undefined
          ? queryParsed.output.anchor_ids
              .split(",")
              .map((s) => s.trim())
              .filter((s) => s.length > 0)
          : undefined;

      const result = await plantaService.generateAnchorsPdfForLoja(
        principal,
        lojaId,
        rawFilter,
      );
      if (!result.success) {
        return sendHttpError(reply, result.error);
      }

      return reply
        .code(200)
        .header("content-type", "application/pdf")
        .header(
          "content-disposition",
          `attachment; filename="ancoras-${lojaId}.pdf"`,
        )
        .send(Buffer.from(result.data));
    }),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/cartaz-entrada/pdf",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        const result = await plantaService.generateEntryPosterPdfForLoja(
          principal,
          lojaId,
        );
        if (!result.success) {
          return sendHttpError(reply, result.error);
        }

        return reply
          .code(200)
          .header("content-type", "application/pdf")
          .header(
            "content-disposition",
            `attachment; filename="cartaz-entrada-${lojaId}.pdf"`,
          )
          .send(Buffer.from(result.data));
      }),
  );
}
