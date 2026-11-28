import type { FastifyInstance, FastifyReply } from "fastify";
import * as v from "valibot";
import type { AdminService, DomainError } from "../domain/admin-service.js";
import type { Result } from "../types/result.js";
import type { AuthHandler, TraceContextUpdater } from "./auth-routes.js";

const UuidSchema = v.pipe(v.string(), v.uuid());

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

function sendDomainResult<T>(
  reply: FastifyReply,
  result: Result<T, DomainError>,
  successStatus: 200 | 201,
) {
  if (!result.success) {
    return reply.code(result.error.statusCode).send({ error: result.error.message });
  }
  return reply.code(successStatus).send(result.data);
}

export function registerAdminRoutes(
  app: FastifyInstance,
  adminService: AdminService,
  withAuth: AuthHandler,
  setTraceContext: TraceContextUpdater,
): void {

  app.post("/redes", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const parsed = v.safeParse(CreateRedeBodySchema, request.body);
      if (!parsed.success) {
        return reply.code(400).send({ error: "Dados de Rede invalidos" });
      }
      return sendDomainResult(
        reply,
        await adminService.createRede(principal, parsed.output),
        201,
      );
    }),
  );

  app.get("/redes", (request, reply) =>
    withAuth(request, reply, async (principal) =>
      sendDomainResult(reply, await adminService.listRedes(principal), 200),
    ),
  );

  app.post<{ Params: { redeId: string } }>(
    "/redes/:redeId/admins",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const redeIdParsed = v.safeParse(UuidSchema, request.params.redeId);
        if (!redeIdParsed.success) {
          return reply.code(400).send({ error: "redeId invalido" });
        }
        setTraceContext(request, redeIdParsed.output);

        const bodyParsed = v.safeParse(
          CreateAccountCredentialsSchema,
          request.body,
        );
        if (!bodyParsed.success) {
          return reply
            .code(400)
            .send({ error: "Credenciais do Admin da Rede invalidas" });
        }

        return sendDomainResult(
          reply,
          await adminService.createRedeAdmin(
            principal,
            redeIdParsed.output,
            bodyParsed.output,
          ),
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
      return sendDomainResult(reply, created, 201);
    }),
  );

  app.get("/lojas", (request, reply) =>
    withAuth(request, reply, async (principal) =>
      sendDomainResult(reply, await adminService.listLojas(principal), 200),
    ),
  );

  app.get<{ Params: { lojaId: string } }>(
    "/lojas/:lojaId",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const lojaIdParsed = v.safeParse(UuidSchema, request.params.lojaId);
        if (!lojaIdParsed.success) {
          return reply.code(400).send({ error: "lojaId invalido" });
        }
        setTraceContext(request, principal.rede_id, lojaIdParsed.output);

        return sendDomainResult(
          reply,
          await adminService.getLojaById(principal, lojaIdParsed.output),
          200,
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

      return sendDomainResult(
        reply,
        await adminService.createOperador(principal, parsed.output),
        201,
      );
    }),
  );

  app.get("/operadores", (request, reply) =>
    withAuth(request, reply, async (principal) =>
      sendDomainResult(
        reply,
        await adminService.listOperadores(principal),
        200,
      ),
    ),
  );

  app.put<{ Params: { accountId: string } }>(
    "/operadores/:accountId/lojas",
    (request, reply) =>
      withAuth(request, reply, async (principal) => {
        const accountIdParsed = v.safeParse(
          UuidSchema,
          request.params.accountId,
        );
        if (!accountIdParsed.success) {
          return reply.code(400).send({ error: "accountId invalido" });
        }

        const bodyParsed = v.safeParse(
          ReassignOperadorLojasBodySchema,
          request.body,
        );
        if (!bodyParsed.success) {
          return reply.code(400).send({ error: "Lista de Lojas invalida" });
        }

        return sendDomainResult(
          reply,
          await adminService.reassignOperadorLojas(
            principal,
            accountIdParsed.output,
            bodyParsed.output.loja_ids,
          ),
          200,
        );
      }),
  );
}
