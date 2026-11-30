import type { FastifyInstance, FastifyReply } from "fastify";
import * as v from "valibot";
import type {
  AlocacoesDomainError,
  AlocacoesService,
} from "../domain/alocacoes-service.js";
import type { Result } from "../types/result.js";
import type { AuthHandler, TraceContextUpdater } from "./auth-routes.js";

const UuidSchema = v.pipe(v.string(), v.uuid());
const NonEmptyTextSchema = v.pipe(v.string(), v.trim(), v.minLength(1));
const PositiveIntParamSchema = v.pipe(
  v.string(),
  v.regex(/^[1-9]\d*$/, "versao invalida"),
  v.transform((raw) => Number.parseInt(raw, 10)),
  v.safeInteger("versao invalida"),
  v.minValue(1, "versao invalida"),
);

const ListLojaCatalogoQuerySchema = v.object({
  q: v.optional(v.string()),
});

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

const CsvContentBodySchema = v.object({
  csv_content: v.string(),
});

function sendAlocacoesResult<T>(
  reply: FastifyReply,
  result: Result<T, AlocacoesDomainError>,
  successStatus: 200 | 201,
): FastifyReply {
  if (!result.success) {
    return reply.code(result.error.statusCode).send({
      error: result.error.message,
      ...(result.error.code ? { code: result.error.code } : {}),
      ...(result.error.errors ? { errors: result.error.errors } : {}),
    });
  }
  return reply.code(successStatus).send(result.data);
}

export function registerAlocacoesRoutes(
  app: FastifyInstance,
  alocacoesService: AlocacoesService,
  withAuth: AuthHandler,
  setTraceContext: TraceContextUpdater,
): void {
  app.get<{ Params: { lojaId: string }; Querystring: { q?: string } }>(
    "/lojas/:lojaId/catalogo",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        const queryParsed = v.safeParse(
          ListLojaCatalogoQuerySchema,
          request.query,
        );
        if (!queryParsed.success) {
          return reply.code(400).send({ error: "Parametro q invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendAlocacoesResult(
          reply,
          await alocacoesService.getLojaCatalogo(
            principal,
            lojaIdParsed.output,
            queryParsed.output.q,
          ),
          200,
        );
      }),
  );

  app.get<{ Params: { lojaId: string; ean: string } }>(
    "/lojas/:lojaId/catalogo/por-ean/:ean",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        const eanParsed = v.safeParse(NonEmptyTextSchema, request.params.ean);
        if (!eanParsed.success) {
          return reply.code(400).send({ error: "EAN invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendAlocacoesResult(
          reply,
          await alocacoesService.findProdutoByEan(
            principal,
            lojaIdParsed.output,
            eanParsed.output,
          ),
          200,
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
        const bodyParsed = v.safeParse(
          DisponibilidadeBodySchema,
          request.body,
        );
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Informe disponivel como booleano." });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendAlocacoesResult(
          reply,
          await alocacoesService.setDisponibilidade(
            principal,
            lojaIdParsed.output,
            prodIdParsed.output,
            bodyParsed.output.disponivel,
          ),
          200,
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/alocacoes",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        const bodyParsed = v.safeParse(CreateAlocacaoBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Dados invalidos para criar Alocacao." });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendAlocacoesResult(
          reply,
          await alocacoesService.upsertAlocacao(
            principal,
            lojaIdParsed.output,
            bodyParsed.output,
          ),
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
        return sendAlocacoesResult(
          reply,
          await alocacoesService.updateAlocacao(
            principal,
            lojaIdParsed.output,
            alocIdParsed.output,
            bodyParsed.output,
          ),
          200,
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
        return sendAlocacoesResult(
          reply,
          await alocacoesService.deleteAlocacao(
            principal,
            lojaIdParsed.output,
            alocIdParsed.output,
          ),
          200,
        );
      }),
  );

  app.post<{ Params: { lojaId: string; versao: string } }>(
    "/lojas/:lojaId/catalogo/rollback/:versao",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        const versaoParsed = v.safeParse(
          PositiveIntParamSchema,
          request.params.versao,
        );
        if (!lojaIdParsed.success || !versaoParsed.success) {
          return reply
            .code(400)
            .send({ error: "lojaId ou versao de catalogo invalida" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendAlocacoesResult(
          reply,
          await alocacoesService.rollbackToVersion(
            principal,
            lojaIdParsed.output,
            versaoParsed.output,
          ),
          200,
        );
      }),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/alocacoes/csv/modelo",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        const result = await alocacoesService.getCsvTemplate(
          principal,
          lojaIdParsed.output,
        );
        if (!result.success) {
          return sendAlocacoesResult(reply, result, 200);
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
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        const bodyParsed = v.safeParse(CsvContentBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Informe csv_content para pre-visualizacao." });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendAlocacoesResult(
          reply,
          await alocacoesService.previewCsv(
            principal,
            lojaIdParsed.output,
            bodyParsed.output.csv_content,
          ),
          200,
        );
      }),
  );

  app.post<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId/alocacoes/csv/confirmar",
    { bodyLimit: 10 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        const bodyParsed = v.safeParse(CsvContentBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Informe csv_content para confirmar importacao." });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);
        return sendAlocacoesResult(
          reply,
          await alocacoesService.confirmCsv(
            principal,
            lojaIdParsed.output,
            bodyParsed.output.csv_content,
          ),
          200,
        );
      }),
  );
}
