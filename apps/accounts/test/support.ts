import { createExecutionContext, env, waitOnExecutionContext } from "cloudflare:test";
import { afterEach, beforeEach, expect, vi } from "vitest";
import worker from "../src/index";

export const BASE = "https://accounts.example.com";
export interface Sent {
  to: string[];
  subject: string;
  text: string;
}
export let sent: Sent[];
let resendStatus: number;
/** What the email service answers from now on. */
export const resendAnswers = (status: number): void => void (resendStatus = status);

beforeEach(async () => {
  sent = [];
  resendStatus = 200;
  vi.spyOn(globalThis, "fetch").mockImplementation(async (_url, init) => {
    if (resendStatus === 200) sent.push(JSON.parse(String(init?.body)) as Sent);
    return new Response("{}", { status: resendStatus });
  });
  await env.DB.batch(["user", "session", "verification", "limits", "deleted_user", "passkey"].map((t) => env.DB.prepare(`DELETE FROM "${t}"`)));
});
afterEach(() => vi.restoreAllMocks());

export interface Answer {
  status: number;
  json: Record<string, unknown>;
  headers: Headers;
}

export async function call(path: string, body?: unknown, headers: Record<string, string> = {}): Promise<Answer> {
  const ctx = createExecutionContext();
  const res = await worker.fetch!(
    new Request(BASE + path, {
      ...(body === undefined ? {} : { method: "POST", body: JSON.stringify(body) }),
      headers: { "content-type": "application/json", "cf-connecting-ip": "1.2.3.4", ...headers },
    }) as Parameters<NonNullable<typeof worker.fetch>>[0],
    env,
    ctx,
  );
  await waitOnExecutionContext(ctx);
  const text = await res.text();
  return { status: res.status, json: text.startsWith("{") ? (JSON.parse(text) as Record<string, unknown>) : {}, headers: res.headers };
}

export const lastCode = (): string => /\b\d{6}\b/.exec(sent.at(-1)?.text ?? "")?.[0] ?? "none";
export const wrong = (code: string): string => (code === "000000" ? "111111" : "000000");

export async function signIn(email: string, headers: Record<string, string> = {}): Promise<{ token: string; cookie: string; userId: string }> {
  await call("/api/code", { email, app: "archive" });
  const a = await call("/api/sign-in", { email, code: lastCode() }, headers);
  expect(a.status).toBe(200);
  return { token: String(a.json["token"]), userId: String(a.json["userId"]), cookie: (a.headers.getSetCookie()[0] ?? "").split(";")[0] ?? "" };
}
export const bearer = (token: string) => ({ authorization: `Bearer ${token}` });
