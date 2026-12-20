import { describe, expect, it } from "vitest";
import { verifyAccess } from "../src/access";
import { fillDays, getHost, getOverview, GRAPHQL_URL } from "../src/analytics";
import worker, { parseDays, rangeFor, type Env } from "../src/index";
import { barChart, esc, niceMax, overviewPage } from "../src/render";

const creds = { accountId: "acct", apiToken: "tok" };

function fakeGraphql(accounts: Record<string, unknown>, seen: unknown[] = []): typeof fetch {
  return (async (input: RequestInfo | URL, init?: RequestInit) => {
    expect(String(input)).toBe(GRAPHQL_URL);
    seen.push(JSON.parse(String(init?.body)));
    return new Response(JSON.stringify({ data: { viewer: { accounts: [accounts] } }, errors: null }));
  }) as typeof fetch;
}

const g = (count: number, visits: number, dimensions: Record<string, string>) => ({ count, sum: { visits }, dimensions });

describe("ranges", () => {
  it("parses days, defaulting to 7", () => {
    expect(parseDays("30")).toBe(30);
    expect(parseDays("1")).toBe(1);
    expect(parseDays("999")).toBe(7);
    expect(parseDays(null)).toBe(7);
  });
  it("builds an inclusive UTC range", () => {
    const now = new Date("2026-12-20T03:00:00Z");
    expect(rangeFor(7, now)).toEqual({ start: "2026-12-14", end: "2026-12-20" });
    expect(rangeFor(1, now)).toEqual({ start: "2026-12-20", end: "2026-12-20" });
  });
  it("fills missing days with zeros", () => {
    const rows = fillDays([{ date: "2026-12-02", views: 5, visits: 2 }], { start: "2026-12-01", end: "2026-12-03" });
    expect(rows.map((r) => r.views)).toEqual([0, 5, 0]);
  });
});

describe("analytics", () => {
  it("maps the overview query", async () => {
    const seen: unknown[] = [];
    const data = await getOverview(
      creds,
      { start: "2026-12-19", end: "2026-12-20" },
      fakeGraphql({ hosts: [g(10, 4, { requestHost: "a.example" })], daily: [g(10, 4, { date: "2026-12-20" })] }, seen),
    );
    expect(data.hosts).toEqual([{ key: "a.example", views: 10, visits: 4 }]);
    expect(data.daily).toEqual([
      { date: "2026-12-19", views: 0, visits: 0 },
      { date: "2026-12-20", views: 10, visits: 4 },
    ]);
    expect((seen[0] as { variables: Record<string, string> }).variables).toEqual({
      accountTag: "acct", start: "2026-12-19", end: "2026-12-20",
    });
  });
  it("labels empty referrers as direct and passes the host", async () => {
    const seen: unknown[] = [];
    const data = await getHost(
      creds,
      { start: "2026-12-20", end: "2026-12-20" },
      "a.example",
      fakeGraphql({ referrers: [g(3, 3, { refererHost: "" })], paths: [g(3, 3, { requestPath: "/" })] }, seen),
    );
    expect(data.referrers[0]?.key).toBe("(direct)");
    expect(data.paths[0]?.key).toBe("/");
    expect((seen[0] as { variables: Record<string, string> }).variables["host"]).toBe("a.example");
  });
  it("surfaces GraphQL errors", async () => {
    const f = (async () => new Response(JSON.stringify({ data: null, errors: [{ message: "nope" }] }))) as typeof fetch;
    await expect(getOverview(creds, { start: "2026-12-20", end: "2026-12-20" }, f)).rejects.toThrow("nope");
  });
});

describe("render", () => {
  it("escapes", () => expect(esc(`<a href="x">'&`)).toBe("&#60;a href=&#34;x&#34;&#62;&#39;&#38;"));
  it("rounds axis max", () => {
    expect(niceMax(0)).toBe(1);
    expect(niceMax(7)).toBe(10);
    expect(niceMax(130)).toBe(200);
    expect(niceMax(400)).toBe(500);
  });
  it("draws one bar group per day", () => {
    const svg = barChart(fillDays([], { start: "2026-12-01", end: "2026-12-07" }));
    expect(svg.match(/class="bar"/g)).toHaveLength(7);
  });
  it("escapes hostnames in the overview", () => {
    const html = overviewPage(
      { days: 7, host: null, hosts: ["<x>"], email: null },
      { hosts: [{ key: "<x>", views: 1, visits: 1 }], daily: [] },
    );
    expect(html).not.toContain("<x>");
    expect(html).toContain("&#60;x&#62;");
  });
});

describe("access", () => {
  const req = (token?: string) => new Request("https://stats.example/", token ? { headers: { "Cf-Access-Jwt-Assertion": token } } : {});
  it("fails closed without config", async () => {
    expect(await verifyAccess(req("a.b.c"), { teamDomain: "", aud: "" })).toMatchObject({ ok: false });
  });
  it("rejects a missing token", async () => {
    expect(await verifyAccess(req(), { teamDomain: "t.cloudflareaccess.com", aud: "aud" })).toEqual({ ok: false, reason: "no Access token" });
  });
  it("accepts a token signed by the team key and checks aud/exp", async () => {
    const pair = (await crypto.subtle.generateKey(
      { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
      true,
      ["sign", "verify"],
    )) as CryptoKeyPair;
    const jwk = (await crypto.subtle.exportKey("jwk", pair.publicKey)) as JsonWebKey;
    const team = "t.cloudflareaccess.com";
    const certs = (async () => new Response(JSON.stringify({ keys: [{ kid: "k1", kty: "RSA", n: jwk.n, e: jwk.e }] }))) as typeof fetch;
    const b64 = (b: ArrayBuffer | Uint8Array) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    const enc = (o: unknown) => b64(new TextEncoder().encode(JSON.stringify(o)));
    const sign = async (payload: unknown) => {
      const data = `${enc({ alg: "RS256", kid: "k1" })}.${enc(payload)}`;
      const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", pair.privateKey, new TextEncoder().encode(data));
      return `${data}.${b64(sig)}`;
    };
    const now = 1_800_000_000_000;
    const good = { aud: ["aud"], iss: `https://${team}`, exp: now / 1000 + 60, email: "me@example.com" };
    expect(await verifyAccess(req(await sign(good)), { teamDomain: team, aud: "aud" }, certs, now)).toEqual({ ok: true, email: "me@example.com" });
    expect(await verifyAccess(req(await sign({ ...good, aud: "other" })), { teamDomain: team, aud: "aud" }, certs, now)).toMatchObject({ ok: false, reason: "wrong audience" });
    expect(await verifyAccess(req(await sign({ ...good, exp: now / 1000 - 1 })), { teamDomain: team, aud: "aud" }, certs, now)).toMatchObject({ ok: false, reason: "expired" });
    const tampered = (await sign(good)).replace(/\.[^.]+\./, `.${enc({ ...good, email: "x@y" })}.`);
    expect(await verifyAccess(req(tampered), { teamDomain: team, aud: "aud" }, certs, now)).toMatchObject({ ok: false, reason: "bad signature" });
  });
});

describe("worker", () => {
  const env: Env = { CF_API_TOKEN: "t", CF_ACCOUNT_ID: "a", ACCESS_TEAM_DOMAIN: "", ACCESS_AUD: "" };
  it("refuses requests when Access isn't configured", async () => {
    const res = await worker.fetch(new Request("https://stats.example/"), env);
    expect(res.status).toBe(403);
  });
  it("404s other paths", async () => {
    const res = await worker.fetch(new Request("https://stats.example/x"), env);
    expect(res.status).toBe(404);
  });
});
