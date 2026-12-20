// Verifies the Cloudflare Access JWT on every request.
//
// Access already blocks anyone who isn't signed in before the request reaches this Worker. This check
// is the second lock: if the Access application is ever deleted or misconfigured, or someone finds
// another route to the Worker, the request still has to carry a token signed by your team's keys for
// this application's audience. It fails closed: no config, no page.
// Docs: https://developers.cloudflare.com/cloudflare-one/identity/authorization-cookie/validating-json/

export interface AccessConfig {
  teamDomain: string; // e.g. "yourteam.cloudflareaccess.com"
  aud: string; // the Access application's AUD tag
}

interface Jwk {
  kid: string;
  kty: string;
  n: string;
  e: string;
  alg?: string;
}

interface JwtHeader {
  alg: string;
  kid: string;
}

interface JwtPayload {
  aud: string | string[];
  iss: string;
  exp: number;
  nbf?: number;
  email?: string;
}

export type AccessResult = { ok: true; email: string | null } | { ok: false; reason: string };

let keyCache: { teamDomain: string; fetchedAt: number; keys: Map<string, CryptoKey> } | null = null;
const KEY_TTL_MS = 60 * 60 * 1000;

function b64urlToBytes(s: string): Uint8Array {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4);
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function decodeJson<T>(part: string): T {
  return JSON.parse(new TextDecoder().decode(b64urlToBytes(part))) as T;
}

async function loadKeys(teamDomain: string, fetcher: typeof fetch): Promise<Map<string, CryptoKey>> {
  if (keyCache && keyCache.teamDomain === teamDomain && Date.now() - keyCache.fetchedAt < KEY_TTL_MS) {
    return keyCache.keys;
  }
  const res = await fetcher(`https://${teamDomain}/cdn-cgi/access/certs`);
  if (!res.ok) throw new Error(`Access certs: HTTP ${res.status}`);
  const body = (await res.json()) as { keys: Jwk[] };
  const keys = new Map<string, CryptoKey>();
  for (const jwk of body.keys) {
    if (jwk.kty !== "RSA") continue;
    const key = await crypto.subtle.importKey(
      "jwk",
      { kty: jwk.kty, n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
      { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
      false,
      ["verify"],
    );
    keys.set(jwk.kid, key);
  }
  keyCache = { teamDomain, fetchedAt: Date.now(), keys };
  return keys;
}

export async function verifyAccess(
  request: Request,
  config: AccessConfig,
  fetcher: typeof fetch = fetch,
  now: number = Date.now(),
): Promise<AccessResult> {
  if (!config.teamDomain || !config.aud) {
    return { ok: false, reason: "ACCESS_TEAM_DOMAIN and ACCESS_AUD are not configured" };
  }
  const token = request.headers.get("Cf-Access-Jwt-Assertion");
  if (!token) return { ok: false, reason: "no Access token" };

  const parts = token.split(".");
  const [h, p, s] = parts;
  if (parts.length !== 3 || !h || !p || !s) return { ok: false, reason: "malformed token" };

  let header: JwtHeader;
  let payload: JwtPayload;
  try {
    header = decodeJson<JwtHeader>(h);
    payload = decodeJson<JwtPayload>(p);
  } catch {
    return { ok: false, reason: "malformed token" };
  }
  if (header.alg !== "RS256") return { ok: false, reason: "unexpected alg" };

  let keys = await loadKeys(config.teamDomain, fetcher);
  let key = keys.get(header.kid);
  if (!key) {
    // Keys rotate: refetch once before giving up.
    keyCache = null;
    keys = await loadKeys(config.teamDomain, fetcher);
    key = keys.get(header.kid);
  }
  if (!key) return { ok: false, reason: "unknown signing key" };

  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    b64urlToBytes(s),
    new TextEncoder().encode(`${h}.${p}`),
  );
  if (!valid) return { ok: false, reason: "bad signature" };

  const auds = Array.isArray(payload.aud) ? payload.aud : [payload.aud];
  if (!auds.includes(config.aud)) return { ok: false, reason: "wrong audience" };
  if (payload.iss !== `https://${config.teamDomain}`) return { ok: false, reason: "wrong issuer" };
  const nowSec = Math.floor(now / 1000);
  if (payload.exp <= nowSec) return { ok: false, reason: "expired" };
  if (payload.nbf !== undefined && payload.nbf > nowSec + 60) return { ok: false, reason: "not yet valid" };

  return { ok: true, email: payload.email ?? null };
}
