import type { FastifyInstance } from "fastify";
import * as v from "valibot";
import type { AlocacoesService } from "../domain/alocacoes-service.js";
import {
  CsvContentBodySchema,
  NonEmptyTextSchema,
  parseUuidOrReply,
  PositiveIntParamSchema,
  SearchQuerySchema,
  sendHttpError,
  sendHttpResult,
  setTraceContext,
  UuidSchema,
} from "../http/route-helpers.js";
import type { AuthHandler } from "./auth-routes.js";

const DisponibilidadeBodySchema = v.object({
  disponivel: v.boolean(),
});

const CreateAlocacaoBodySchema = v.object({
  produto_id: UuidSchema,
  posicao_id: NonEmptyTextSchema,
  tipo: v.picklist(["principal", "secundaria"]),
  dica: v.optional(v.nullable(v.string())),
});

const UpdateAlocacaoBodySchema = v.object({
  tipo: v.picklist(["principal", "secundaria"]),
  dica: v.optional(v.nullable(v.string())),
});

export function registerAlocacoesRoutes(
  app: FastifyInstance,
  alocacoesService: AlocacoesService,
  withAuth: AuthHandler,
): void {
  app.get<{ Params: { lojaId: string }; Querystring: { q?: string } }>(
    "/lojas/:lojaId/catalogo",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        const queryParsed = v.safeParse(SearchQuerySchema, request.query);
        if (!queryParsed.success) {
          return reply.code(400).send({ error: "Parametro q invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaId);
        return sendHttpResult(
          reply,
          await alocacoesService.getLojaCatalogo(principal, lojaId, queryParsed.output.q),
        );
      }),
  );

  app.get<{ Params: { lojaId: string; ean: string } }>(
    "/lojas/:lojaId/catalogo/por-ean/:ean",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        const eanParsed = v.safeParse(NonEmptyTextSchema, request.params.ean);
        if (!eanParsed.success) {
          return reply.code(400).send({ error: "EAN invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaId);
        return sendHttpResult(
          reply,
          await alocacoesService.findProdutoByEan(principal, lojaId, eanParsed.output),
        );
      }),
  );

  app.put<{ Params: { lojaId: string; produtoId: string } }>(
    "/lojas/:lojaId/catalogo/produtos/:produtoId/disponibilidade",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        const prodIdParsed = v.safeParse(UuidSchema, request.params.produtoId);
        if (!lojaIdParsed.success || !prodIdParsed.success) {
          return reply
            .code(400)
            .send({ error: "lojaId ou produtoId invalido" });
        }
        const bodyParsed = v.safeParse(DisponibilidadeBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Informe disponivel como booleano." });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendHttpResult(
          reply,
          await alocacoesService.setDisponibilidade(
            principal,
            lojaIdParsed.output,
            prodIdParsed.output,
            bodyParsed.output.disponivel,
          ),
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/alocacoes",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        const bodyParsed = v.safeParse(CreateAlocacaoBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Dados invalidos para criar Alocacao." });
        }
        setTraceContext(request, principal.rede_id, lojaId);
        return sendHttpResult(
          reply,
          await alocacoesService.upsertAlocacao(principal, lojaId, bodyParsed.output),
          201,
        );
      }),
  );

  app.put<{ Params: { lojaId: string; alocacaoId: string } }>(
    "/lojas/:lojaId/alocacoes/:alocacaoId",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        const alocIdParsed = v.safeParse(UuidSchema, request.params.alocacaoId);
        if (!lojaIdParsed.success || !alocIdParsed.success) {
          return reply
            .code(400)
            .send({ error: "lojaId ou alocacaoId invalido" });
        }
        const bodyParsed = v.safeParse(UpdateAlocacaoBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Dados invalidos para atualizar Alocacao." });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendHttpResult(
          reply,
          await alocacoesService.updateAlocacao(
            principal,
            lojaIdParsed.output,
            alocIdParsed.output,
            bodyParsed.output,
          ),
        );
      }),
  );

  app.delete<{ Params: { lojaId: string; alocacaoId: string } }>(
    "/lojas/:lojaId/alocacoes/:alocacaoId",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        const alocIdParsed = v.safeParse(UuidSchema, request.params.alocacaoId);
        if (!lojaIdParsed.success || !alocIdParsed.success) {
          return reply
            .code(400)
            .send({ error: "lojaId ou alocacaoId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendHttpResult(
          reply,
          await alocacoesService.deleteAlocacao(
            principal,
            lojaIdParsed.output,
            alocIdParsed.output,
          ),
        );
      }),
  );

  app.post<{ Params: { lojaId: string; versao: string } }>(
    "/lojas/:lojaId/catalogo/rollback/:versao",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        const versaoParsed = v.safeParse(PositiveIntParamSchema, request.params.versao);
        if (!lojaIdParsed.success || !versaoParsed.success) {
          return reply
            .code(400)
            .send({ error: "lojaId ou versao de catalogo invalida" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendHttpResult(
          reply,
          await alocacoesService.rollbackToVersion(
            principal,
            lojaIdParsed.output,
            versaoParsed.output,
          ),
        );
      }),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/alocacoes/csv/modelo",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);
        const result = await alocacoesService.getCsvTemplate(principal, lojaId);
        if (!result.success) {
          return sendHttpError(reply, result.error);
        }
        return reply
          .code(200)
          .header("Content-Type", result.data.contentType)
          .header(
            "Content-Disposition",
            `attachment; filename="${result.data.fileName}"`,
          )
          .send(result.data.content);
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/alocacoes/csv/preview",
    { bodyLimit: 10 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        const bodyParsed = v.safeParse(CsvContentBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Informe csv_content para pre-visualizacao." });
        }
        setTraceContext(request, principal.rede_id, lojaId);
        return sendHttpResult(
          reply,
          await alocacoesService.previewCsv(
            principal,
            lojaId,
            bodyParsed.output.csv_content,
          ),
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/alocacoes/csv/confirmar",
    { bodyLimit: 10 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        const bodyParsed = v.safeParse(CsvContentBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Informe csv_content para confirmar importacao." });
        }
        setTraceContext(request, principal.rede_id, lojaId);
        return sendHttpResult(
          reply,
          await alocacoesService.confirmCsv(
            principal,
            lojaId,
            bodyParsed.output.csv_content,
          ),
        );
      }),
  );
}
