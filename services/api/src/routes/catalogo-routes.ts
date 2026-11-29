import type { FastifyInstance, FastifyReply } from "fastify";
import * as v from "valibot";
import type {
  CatalogoDomainError,
  CatalogoService,
} from "../domain/catalogo-service.js";
import type { Result } from "../types/result.js";
import type { AuthHandler, TraceContextUpdater } from "./auth-routes.js";

const UuidSchema = v.pipe(v.string(), v.uuid());
const NonEmptyTextSchema = v.pipe(v.string(), v.trim(), v.minLength(1));

const UpsertProdutoBodySchema = v.object({
  codigo_interno: NonEmptyTextSchema,
  nome: NonEmptyTextSchema,
  marca: v.optional(v.nullable(v.string())),
  categoria: v.optional(v.nullable(v.string())),
  eans: v.optional(v.array(v.string()), []),
  sinonimos: v.optional(v.array(v.string()), []),
  disponivel: v.optional(v.boolean()),
});

const UploadFotoBodySchema = v.object({
  file_name: NonEmptyTextSchema,
  content_type: NonEmptyTextSchema,
  content_base64: v.pipe(v.string(), v.minLength(1)),
});

const CsvContentBodySchema = v.object({
  csv_content: v.string(),
});

const ListProdutosQuerySchema = v.object({
  q: v.optional(v.string()),
});

const FotoVariantSchema = v.picklist(["original", "miniatura"]);

function sendCatalogoResult<T>(
  reply: FastifyReply,
  result: Result<T, CatalogoDomainError>,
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

export function registerCatalogoRoutes(
  app: FastifyInstance,
  catalogoService: CatalogoService,
  withAuth: AuthHandler,
  setTraceContext: TraceContextUpdater,
): void {
  app.get<{ Querystring: { q?: string } }>(
    "/catalogo/produtos",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const parsedQuery = v.safeParse(ListProdutosQuerySchema, request.query);
        if (!parsedQuery.success) {
          return reply.code(400).send({ error: "Parametro de busca invalido." });
        }
        setTraceContext(request, principal.rede_id, null);
        const result = await catalogoService.listProdutos(
          principal,
          parsedQuery.output.q,
        );
        if (!result.success) {
          return sendCatalogoResult(reply, result, 200);
        }
        return reply.code(200).send({ produtos: result.data });
      }),
  );

  app.get<{ Params: { produtoId: string } }>(
    "/catalogo/produtos/:produtoId",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const parsedId = v.safeParse(UuidSchema, request.params.produtoId);
        if (!parsedId.success) {
          return reply.code(400).send({ error: "produtoId invalido" });
        }
        setTraceContext(request, principal.rede_id, null);
        return sendCatalogoResult(
          reply,
          await catalogoService.getProduto(principal, parsedId.output),
          200,
        );
      }),
  );

  app.post("/catalogo/produtos", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const parsedBody = v.safeParse(UpsertProdutoBodySchema, request.body);
      if (!parsedBody.success) {
        return reply
          .code(400)
          .send({ error: "Dados invalidos para Produto." });
      }
      setTraceContext(request, principal.rede_id, null);
      return sendCatalogoResult(
        reply,
        await catalogoService.createProduto(principal, parsedBody.output),
        201,
      );
    }),
  );

  app.put<{ Params: { produtoId: string } }>(
    "/catalogo/produtos/:produtoId",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const parsedId = v.safeParse(UuidSchema, request.params.produtoId);
        if (!parsedId.success) {
          return reply.code(400).send({ error: "produtoId invalido" });
        }
        const parsedBody = v.safeParse(UpsertProdutoBodySchema, request.body);
        if (!parsedBody.success) {
          return reply
            .code(400)
            .send({ error: "Dados invalidos para atualizar Produto." });
        }
        setTraceContext(request, principal.rede_id, null);
        return sendCatalogoResult(
          reply,
          await catalogoService.updateProduto(
            principal,
            parsedId.output,
            parsedBody.output,
          ),
          200,
        );
      }),
  );

  app.post<{ Params: { produtoId: string } }>(
    "/catalogo/produtos/:produtoId/foto",
    { bodyLimit: 10 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const parsedId = v.safeParse(UuidSchema, request.params.produtoId);
        if (!parsedId.success) {
          return reply.code(400).send({ error: "produtoId invalido" });
        }
        const parsedBody = v.safeParse(UploadFotoBodySchema, request.body);
        if (!parsedBody.success) {
          return reply
            .code(400)
            .send({ error: "Payload de foto invalido." });
        }
        setTraceContext(request, principal.rede_id, null);
        return sendCatalogoResult(
          reply,
          await catalogoService.uploadFoto(
            principal,
            parsedId.output,
            parsedBody.output,
          ),
          200,
        );
      }),
  );

  app.get<{ Params: { produtoId: string; variant: string } }>(
    "/catalogo/produtos/:produtoId/foto/:variant",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const parsedId = v.safeParse(UuidSchema, request.params.produtoId);
        if (!parsedId.success) {
          return reply.code(400).send({ error: "produtoId invalido" });
        }
        const parsedVariant = v.safeParse(
          FotoVariantSchema,
          request.params.variant,
        );
        if (!parsedVariant.success) {
          return reply.code(400).send({ error: "Variante de foto invalida" });
        }
        setTraceContext(request, principal.rede_id, null);
        const result = await catalogoService.downloadFoto(
          principal,
          parsedId.output,
          parsedVariant.output,
        );
        if (!result.success) {
          return sendCatalogoResult(reply, result, 200);
        }
        return reply
          .code(200)
          .header("Content-Type", result.data.contentType)
          .send(Buffer.from(result.data.body));
      }),
  );

  app.get("/catalogo/produtos/csv/modelo", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      setTraceContext(request, principal.rede_id, null);
      const result = catalogoService.getCsvTemplate(principal);
      if (!result.success) {
        return sendCatalogoResult(reply, result, 200);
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

  app.post(
    "/catalogo/produtos/csv/preview",
    { bodyLimit: 10 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const parsedBody = v.safeParse(CsvContentBodySchema, request.body);
        if (!parsedBody.success) {
          return reply
            .code(400)
            .send({ error: "Informe csv_content para pre-visualizacao." });
        }
        setTraceContext(request, principal.rede_id, null);
        return sendCatalogoResult(
          reply,
          catalogoService.previewCsv(principal, parsedBody.output.csv_content),
          200,
        );
      }),
  );

  app.post(
    "/catalogo/produtos/csv/confirmar",
    { bodyLimit: 10 * 1024 * 1024 },
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const parsedBody = v.safeParse(CsvContentBodySchema, request.body);
        if (!parsedBody.success) {
          return reply
            .code(400)
            .send({ error: "Informe csv_content para confirmar importacao." });
        }
        setTraceContext(request, principal.rede_id, null);
        return sendCatalogoResult(
          reply,
          await catalogoService.confirmCsv(
            principal,
            parsedBody.output.csv_content,
          ),
          200,
        );
      }),
  );
}
