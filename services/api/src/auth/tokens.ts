import { createHash, randomBytes } from "node:crypto";
import { jwtVerify, SignJWT } from "jose";
import * as v from "valibot";
import { ADMIN_ROLES, type AuthenticatedPrincipal } from "../domain/roles.js";
import { err, ok, type Result } from "../types/result.js";

export type JwtConfig = {
  secret: string;
  accessTtlSeconds: number;
  refreshTtlSeconds: number;
};

const PrincipalClaimsSchema = v.object({
  sub: v.pipe(v.string(), v.minLength(1)),
  email: v.pipe(v.string(), v.email()),
  role: v.picklist([
    ADMIN_ROLES.ADMIN_PLATAFORMA,
    ADMIN_ROLES.ADMIN_REDE,
    ADMIN_ROLES.OPERADOR_LOJA,
  ]),
  rede_id: v.nullable(v.string()),
  loja_ids: v.array(v.string()),
});

function secretKey(secret: string): Uint8Array {
  return new TextEncoder().encode(secret);
}

export async function issueAccessToken(
  principal: AuthenticatedPrincipal,
  config: JwtConfig,
): Promise<string> {
  return new SignJWT({
    email: principal.email,
    role: principal.role,
    rede_id: principal.rede_id,
    loja_ids: principal.loja_ids,
  })
    .setProtectedHeader({ alg: "HS256" })
    .setSubject(principal.id)
    .setIssuedAt()
    .setExpirationTime(`${config.accessTtlSeconds}s`)
    .sign(secretKey(config.secret));
}

export async function verifyAccessToken(
  token: string,
  secret: string,
): Promise<Result<AuthenticatedPrincipal, string>> {
  try {
    const { payload } = await jwtVerify(token, secretKey(secret), {
      algorithms: ["HS256"],
    });
    const parsed = v.safeParse(PrincipalClaimsSchema, payload);
    if (!parsed.success) {
      return err("Claims de acesso invalidas");
    }

    return ok({
      id: parsed.output.sub,
      email: parsed.output.email,
      role: parsed.output.role,
      rede_id: parsed.output.rede_id,
      loja_ids: parsed.output.loja_ids,
    });
  } catch {
    return err("Token de acesso invalido ou expirado");
  }
}

export function generateRefreshToken(): string {
  return randomBytes(32).toString("base64url");
}

export function hashRefreshToken(rawToken: string): string {
  return createHash("sha256").update(rawToken).digest("hex");
}
