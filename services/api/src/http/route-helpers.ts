import type { FastifyReply, FastifyRequest } from "fastify";
import * as v from "valibot";
import type { Result } from "../types/result.js";

type RequestTraceMeta = {
  startNs: bigint;
  requestId: string;
  redeId: string | null;
  lojaId: string | null;
};

declare module "fastify" {
  interface FastifyRequest {
    traceMeta: RequestTraceMeta | null;
  }
}

export const UuidSchema = v.pipe(v.string(), v.uuid());
export const NonEmptyTextSchema = v.pipe(v.string(), v.trim(), v.minLength(1));
export const PositiveIntParamSchema = v.pipe(
  v.string(),
  v.regex(/^[1-9]\d*$/, "versao invalida"),
  v.transform((raw) => Number.parseInt(raw, 10)),
  v.safeInteger("versao invalida"),
  v.minValue(1, "versao invalida"),
);
export const FotoVariantSchema = v.picklist(["original", "miniatura"]);
export const CsvContentBodySchema = v.object({
  csv_content: v.string(),
});
export const SearchQuerySchema = v.object({
  q: v.optional(v.string()),
});

type HttpDomainError = {
  statusCode: number;
  message: string;
};

export function setTraceContext(
  request: FastifyRequest,
  redeId: string | null,
  lojaId?: string | null,
): void {
  const trace = request.traceMeta;
  if (!trace) return;
  if (redeId !== null) {
    trace.redeId = redeId;
  }
  if (lojaId !== undefined) {
    trace.lojaId = lojaId;
  }
}

export function parseUuidOrReply(
  reply: FastifyReply,
  raw: string,
  errorMessage = "lojaId invalido",
): string | null {
  const parsed = v.safeParse(UuidSchema, raw);
  if (!parsed.success) {
    void reply.code(400).send({ error: errorMessage });
    return null;
  }
  return parsed.output;
}

export function sendHttpError(
  reply: FastifyReply,
  error: HttpDomainError,
): FastifyReply {
  const body: Record<string, unknown> = { error: error.message };
  for (const [key, value] of Object.entries(error)) {
    if (key !== "statusCode" && key !== "message" && value !== undefined) {
      body[key] = value;
    }
  }
  return reply.code(error.statusCode).send(body);
}

export function sendHttpResult<T, E extends HttpDomainError>(
  reply: FastifyReply,
  result: Result<T, E>,
  successStatus: 200 | 201 = 200,
): FastifyReply {
  if (!result.success) {
    return sendHttpError(reply, result.error);
  }
  return reply.code(successStatus).send(result.data);
}
