import { env } from "cloudflare:test";
import { describe, expect, it } from "vitest";
import { reviewCode } from "../src/review";
import { bearer, call, lastCode, sent, wrong } from "./support";

const email = "review@example.com";
const code = "246810";

describe("the stores' reviewers", () => {
  it("sign in with the same code every time, and no email is sent", async () => {
    for (let i = 0; i < 2; i++) {
      expect((await call("/api/code", { email, app: "archive", link: true })).status).toBe(200);
      expect((await call("/api/sign-in", { email, code })).json["email"]).toBe(email);
    }
    expect(sent).toEqual([]);
  });

  it("have to ask for the code first, and get no more tries than anyone", async () => {
    expect((await call("/api/sign-in", { email, code })).json).toEqual({ error: "code_expired" });
    await call("/api/code", { email });
    for (let i = 0; i < 4; i++) await call("/api/sign-in", { email, code: wrong(code) });
    expect((await call("/api/sign-in", { email, code: wrong(code) })).json).toEqual({ error: "code_locked" });
    expect((await call("/api/sign-in", { email, code })).status).toBe(400);
  });

  it("can delete the account and sign in again", async () => {
    await call("/api/code", { email });
    const token = String((await call("/api/sign-in", { email, code })).json["token"]);
    expect((await call("/api/delete/code", {}, bearer(token))).status).toBe(200);
    expect((await call("/api/delete", { code }, bearer(token))).status).toBe(200);
    expect(sent).toEqual([]);
    await call("/api/code", { email });
    expect((await call("/api/sign-in", { email, code })).status).toBe(200);
  });

  it("are the only ones it works for", async () => {
    await call("/api/code", { email: "a@example.com" });
    expect(sent).toHaveLength(1);
    if (lastCode() !== code) expect((await call("/api/sign-in", { email: "a@example.com", code })).status).toBe(400);
    expect(reviewCode(env, "a@example.com")).toBeUndefined();
  });

  it("have no such account without a proper code or address", () => {
    const { REVIEW_CODE: _, ...without } = env;
    expect(reviewCode(without, email)).toBeUndefined();
    expect(reviewCode({ ...env, REVIEW_CODE: "" }, email)).toBeUndefined();
    expect(reviewCode({ ...env, REVIEW_CODE: "12345" }, email)).toBeUndefined();
    expect(reviewCode({ ...env, REVIEW_EMAIL: "" }, "")).toBeUndefined();
  });
});
