import type { MiddlewareHandler } from "hono";
import type { AppEnv } from "../env";
import { apiError, isJsonContentType, MAX_BODY_BYTES } from "./http";

const SAFE = new Set(["GET", "HEAD", "OPTIONS"]);

/** The family app's cookieless bearer-auth routes (docs/family-app/04-parent-auth.md §6.2): not CSRF-able. */
export const FAMILY_PREFIX = "/api/family/";

/**
 * CSRF defence for every non-GET /api request (§3.6). Paths under /api/family/ skip only the Origin /
 * Sec-Fetch-Site test (no cookie is read or set there); the size and JSON checks apply to every path.
 */
export const originCheck: MiddlewareHandler<AppEnv> = async (c, next) => {
  if (SAFE.has(c.req.method)) return next();

  if (!c.req.path.startsWith(FAMILY_PREFIX)) {
    const origin = c.req.header("Origin");
    const sameOrigin =
      origin !== undefined ? origin === c.env.APP_ORIGIN : c.req.header("Sec-Fetch-Site") === "same-origin";
    if (!sameOrigin) return apiError(c, 403, "forbidden", "Cross-origin request refused");
  }

  const len = c.req.header("Content-Length");
  const hasBody = (len !== undefined && len !== "0") || c.req.header("Transfer-Encoding") !== undefined;
  if (len !== undefined && Number(len) > MAX_BODY_BYTES) {
    return apiError(c, 413, "payload_too_large", "Request body too large");
  }
  if (hasBody && !isJsonContentType(c)) {
    return apiError(c, 400, "bad_request", "Content-Type must be application/json");
  }
  return next();
};
