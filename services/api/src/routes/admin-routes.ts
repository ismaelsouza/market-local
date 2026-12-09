import type { FastifyInstance } from "fastify";
import * as v from "valibot";
import type { AdminService } from "../domain/admin-service.js";
import {
  parseUuidOrReply,
  sendHttpResult,
  setTraceContext,
  UuidSchema,
} from "../http/route-helpers.js";
import type { AuthHandler } from "./auth-routes.js";

const CreateRedeBodySchema = v.object({
  nome: v.pipe(v.string(), v.trim(), v.minLength(2)),
  slug: v.pipe(v.string(), v.trim(), v.regex(/^[a-z0-9-]+$/)),
});

const CreateAccountCredentialsSchema = v.object({
  email: v.pipe(v.string(), v.trim(), v.email()),
  password: v.pipe(v.string(), v.minLength(8)),
});

const CreateLojaBodySchema = v.pipe(
  v.object({
    codigo: v.pipe(v.string(), v.trim(), v.minLength(1)),
    nome: v.pipe(v.string(), v.trim(), v.minLength(2)),
    latitude: v.optional(
      v.nullable(v.pipe(v.number(), v.minValue(-90), v.maxValue(90))),
    ),
    longitude: v.optional(
      v.nullable(v.pipe(v.number(), v.minValue(-180), v.maxValue(180))),
    ),
  }),
  v.check(
    (input) =>
      (input.latitude == null && input.longitude == null) ||
      (input.latitude != null && input.longitude != null),
    "Latitude e longitude devem ser informadas em conjunto",
  ),
);

const CreateOperadorBodySchema = v.object({
  ...CreateAccountCredentialsSchema.entries,
  loja_ids: v.pipe(v.array(UuidSchema), v.minLength(1)),
});

const ReassignOperadorLojasBodySchema = v.object({
  loja_ids: v.pipe(v.array(UuidSchema), v.minLength(1)),
});

export function registerAdminRoutes(
  app: FastifyInstance,
  adminService: AdminService,
  withAuth: AuthHandler,
): void {
  app.post("/redes", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const parsed = v.safeParse(CreateRedeBodySchema, request.body);
      if (!parsed.success) {
        return reply.code(400).send({ error: "Dados de Rede invalidos" });
      }
      return sendHttpResult(
        reply,
        await adminService.createRede(principal, parsed.output),
        201,
      );
    }),
  );

  app.get("/redes", (request, reply) =>
    withAuth(request, reply, async (principal) =>
      sendHttpResult(reply, await adminService.listRedes(principal)),
    ),
  );

  app.post<{ Params: { redeId: string } }>(
    "/redes/:redeId/admins",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const redeId = parseUuidOrReply(reply, request.params.redeId, "redeId invalido");
        if (!redeId) return reply;
        setTraceContext(request, redeId);

        const bodyParsed = v.safeParse(CreateAccountCredentialsSchema, request.body);
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Credenciais do Admin da Rede invalidas" });
        }

        return sendHttpResult(
          reply,
          await adminService.createRedeAdmin(principal, redeId, bodyParsed.output),
          201,
        );
      }),
  );

  app.post("/lojas", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const parsed = v.safeParse(CreateLojaBodySchema, request.body);
      if (!parsed.success) {
        return reply.code(400).send({ error: "Dados de Loja invalidos" });
      }

      const created = await adminService.createLoja(principal, {
        codigo: parsed.output.codigo,
        nome: parsed.output.nome,
        latitude: parsed.output.latitude ?? null,
        longitude: parsed.output.longitude ?? null,
      });
      if (created.success) {
        setTraceContext(request, created.data.rede_id, created.data.id);
      }
      return sendHttpResult(reply, created, 201);
    }),
  );

  app.get("/lojas", (request, reply) =>
    withAuth(request, reply, async (principal) =>
      sendHttpResult(reply, await adminService.listLojas(principal)),
    ),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaId = parseUuidOrReply(reply, request.params.lojaId);
        if (!lojaId) return reply;
        setTraceContext(request, principal.rede_id, lojaId);

        return sendHttpResult(
          reply,
          await adminService.getLojaById(principal, lojaId),
        );
      }),
  );

  app.post("/operadores", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const parsed = v.safeParse(CreateOperadorBodySchema, request.body);
      if (!parsed.success) {
        return reply
          .code(400)
          .send({ error: "Dados de Operador da Loja invalidos" });
      }

      return sendHttpResult(
        reply,
        await adminService.createOperador(principal, parsed.output),
        201,
      );
    }),
  );

  app.get("/operadores", (request, reply) =>
    withAuth(request, reply, async (principal) =>
      sendHttpResult(reply, await adminService.listOperadores(principal)),
    ),
  );

  app.put<{ Params: { accountId: string } }>(
    "/operadores/:accountId/lojas",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const accountId = parseUuidOrReply(
          reply,
          request.params.accountId,
          "accountId invalido",
        );
        if (!accountId) return reply;

        const bodyParsed = v.safeParse(ReassignOperadorLojasBodySchema, request.body);
        if (!bodyParsed.success) {
          return reply.code(400).send({ error: "Lista de Lojas invalida" });
        }

        return sendHttpResult(
          reply,
          await adminService.reassignOperadorLojas(
            principal,
            accountId,
            bodyParsed.output.loja_ids,
          ),
        );
      }),
  );
}
