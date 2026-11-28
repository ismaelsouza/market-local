import type { FastifyRequest } from "fastify";
import type { AuthenticatedPrincipal } from "../domain/roles.js";
import { err, ok, type Result } from "../types/result.js";
import { verifyAccessToken } from "./tokens.js";

export type AuthFailure = {
  statusCode: 401;
  message: string;
};

export async function authenticateBearer(
  request: FastifyRequest,
  jwtSecret: string,
): Promise<Result<AuthenticatedPrincipal, AuthFailure>> {
  const header = request.headers.authorization;
  if (typeof header !== "string" || !header.startsWith("Bearer ")) {
    return err({ statusCode: 401, message: "Token de acesso ausente" });
  }

  const rawToken = header.slice("Bearer ".length).trim();
  if (rawToken.length === 0) {
    return err({ statusCode: 401, message: "Token de acesso vazio" });
  }

  const verified = await verifyAccessToken(rawToken, jwtSecret);
  if (!verified.success) {
    return err({ statusCode: 401, message: verified.error });
  }

  return ok(verified.data);
}
