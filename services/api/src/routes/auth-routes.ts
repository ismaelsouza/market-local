import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import * as v from "valibot";
import type { AuthService } from "../auth/auth-service.js";
import { authenticateBearer } from "../auth/rbac.js";
import type { AuthenticatedPrincipal } from "../domain/roles.js";

const LoginBodySchema = v.object({
  email: v.pipe(v.string(), v.trim(), v.email()),
  password: v.pipe(v.string(), v.minLength(1)),
});

const RefreshBodySchema = v.object({
  refresh_token: v.pipe(v.string(), v.trim(), v.minLength(1)),
});

export type TraceContextUpdater = (
  request: FastifyRequest,
  redeId: string | null,
  lojaId?: string | null,
) => void;

export type AuthHandler = (
  request: FastifyRequest,
  reply: FastifyReply,
  handler: (principal: AuthenticatedPrincipal) => Promise<unknown>,
) => Promise<unknown>;

export function createAuthHandler(
  jwtSecret: string,
  setTraceContext: TraceContextUpdater,
): AuthHandler {
  return async (request, reply, handler) => {
    const auth = await authenticateBearer(request, jwtSecret);
    if (!auth.success) {
      return reply.code(auth.error.statusCode).send({ error: auth.error.message });
    }
    setTraceContext(request, auth.data.rede_id);
    return handler(auth.data);
  };
}

export function registerAuthRoutes(
  app: FastifyInstance,
  authService: AuthService,
  withAuth: AuthHandler,
  setTraceContext: TraceContextUpdater,
): void {
  app.post("/auth/login", async (request, reply) => {
    const parsed = v.safeParse(LoginBodySchema, request.body);
    if (!parsed.success) {
      return reply.code(400).send({ error: "Payload de login invalido" });
    }

    const session = await authService.login(
      parsed.output.email,
      parsed.output.password,
    );
    if (!session.success) {
      return reply.code(401).send({ error: session.error.message });
    }

    setTraceContext(request, session.data.account.rede_id);
    return reply.code(200).send(session.data);
  });

  app.post("/auth/refresh", async (request, reply) => {
    const parsed = v.safeParse(RefreshBodySchema, request.body);
    if (!parsed.success) {
      return reply.code(400).send({ error: "Refresh token obrigatorio" });
    }

    const session = await authService.refresh(parsed.output.refresh_token);
    if (!session.success) {
      return reply.code(401).send({ error: session.error.message });
    }

    setTraceContext(request, session.data.account.rede_id);
    return reply.code(200).send(session.data);
  });

  app.post("/auth/logout", async (request, reply) => {
    const parsed = v.safeParse(RefreshBodySchema, request.body);
    if (!parsed.success) {
      return reply.code(400).send({ error: "Refresh token obrigatorio" });
    }

    await authService.logout(parsed.output.refresh_token);
    return reply.code(204).send();
  });

  app.get("/auth/me", (request, reply) =>
    withAuth(request, reply, async (principal) => {
      const freshPrincipal = await authService.getPrincipalById(principal.id);
      if (!freshPrincipal) {
        return reply.code(401).send({ error: "Conta nao encontrada" });
      }
      return reply.code(200).send(freshPrincipal);
    }),
  );
}
