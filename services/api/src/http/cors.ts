import type { FastifyInstance } from "fastify";

export function registerCors(app: FastifyInstance, corsOrigin: string): void {
  app.addHook("onRequest", async (request, reply) => {
    reply.header("access-control-allow-origin", corsOrigin);
    reply.header(
      "access-control-allow-methods",
      "GET, POST, PUT, PATCH, DELETE, OPTIONS",
    );
    reply.header(
      "access-control-allow-headers",
      "Content-Type, Authorization, X-Request-Id, X-Rede-Id, X-Loja-Id",
    );

    if (request.method === "OPTIONS") {
      return reply.code(204).send();
    }
  });
}
