import { env } from "cloudflare:test";
import { expect, it } from "vitest";
import { ANDROID_ORIGINS } from "../src/apps";
import { bearer, call, signIn } from "./support";
import { device } from "./device";

const RP = "example.com"; // PASSKEY_DOMAIN in vitest.config.ts
const ARCHIVE = ANDROID_ORIGINS[0] ?? "";
type Options = { options: { challenge: string; excludeCredentials?: unknown[] }; ticket: string };

const options = async (purpose: string, headers: Record<string, string> = {}): Promise<Options> => {
  const a = await call("/api/passkeys/options", { purpose }, headers);
  expect(a.status).toBe(200);
  return a.json as unknown as Options;
};
async function add(token: string, from: string, headers: Record<string, string> = {}) {
  const phone = await device(from, RP);
  const { options: o, ticket } = await options("add", { ...bearer(token), ...headers });
  const done = await call("/api/passkeys/add", { ticket, response: phone.register(o.challenge), name: "Android" }, { ...bearer(token), ...headers });
  return { phone, done };
}

it("knows an app by its signing key, as Android writes it", () => {
  expect(ARCHIVE).toBe("android:apk-key-hash:6CmcotVQs1yY10fPVnGtnDG4nj4b_yl9G8PhU4dvAGA");
});

it.each([
  ["an Android app", ARCHIVE],
  ["an iPhone app", `https://${RP}`],
])("adds a passkey in %s and signs in with it", async (_, from) => {
  const me = await signIn("dana@example.com");
  const { phone, done } = await add(me.token, from);
  expect(done).toMatchObject({ status: 200, json: { ok: true } });
  expect((await options("add", bearer(me.token))).options).toMatchObject({
    excludeCredentials: [{ id: phone.id }],
    authenticatorSelection: { authenticatorAttachment: "platform", residentKey: "required", userVerification: "required" },
  });

  const { options: o, ticket } = await options("sign-in");
  const response = await phone.signIn(o.challenge);
  const a = await call("/api/passkeys/sign-in", { ticket, response }, { "x-tlt-client": "archive/android" });
  expect(a.json).toMatchObject({ email: "dana@example.com", userId: me.userId });
  const account = await call("/api/account", undefined, bearer(String(a.json["token"])));
  expect(account.json).toMatchObject({ passkeys: [{ name: "Android" }] });
  expect(account.json["devices"]).toContainEqual(expect.objectContaining({ client: "Chassidus Archive, Android", current: true }));
  // Once only.
  expect(await call("/api/passkeys/sign-in", { ticket, response })).toMatchObject({ status: 400, json: { error: "passkey_expired" } });
});

it("takes no passkey of an app that it doesn't know, and nothing in place of a ticket", async () => {
  const me = await signIn("dana@example.com");
  expect((await add(me.token, "android:apk-key-hash:AAAA")).done).toMatchObject({ status: 400, json: { error: "passkey_failed" } });
  const { phone } = await add(me.token, ARCHIVE);
  const { options: o, ticket } = await options("sign-in");
  const response = await phone.signIn(o.challenge);
  for (const bad of [undefined, "", me.cookie, `${ticket}; ${me.cookie}`]) {
    expect((await call("/api/passkeys/sign-in", { ticket: bad, response })).json).toEqual({ error: "bad_request" });
  }
  expect((await call("/api/passkeys/sign-in", { ticket, response: await phone.signIn("AAAA") })).json).toEqual({ error: "passkey_failed" });
});

it("says when a passkey was removed, which is no session that ended", async () => {
  const me = await signIn("dana@example.com");
  const { phone } = await add(me.token, ARCHIVE);
  await env.DB.prepare(`DELETE FROM passkey`).run();
  const { options: o, ticket } = await options("sign-in");
  expect(await call("/api/passkeys/sign-in", { ticket, response: await phone.signIn(o.challenge) })).toMatchObject({ status: 400, json: { error: "passkey_unknown" } });
});

it("adds one only for who signed in just now", async () => {
  expect(await call("/api/passkeys/options", { purpose: "add" })).toMatchObject({ status: 401, json: { error: "signed_out" } });
  const me = await signIn("dana@example.com");
  await env.DB.prepare(`UPDATE session SET createdAt = ?1`).bind(new Date(Date.now() - 3600_000).toISOString()).run();
  expect(await call("/api/passkeys/options", { purpose: "add" }, bearer(me.token))).toMatchObject({ status: 403, json: { error: "not_fresh" } });
});

it("works in a web app that is named in full, made wherever the browser offers", async () => {
  const web = { origin: "https://app.example.com" };
  const me = await signIn("dana@example.com");
  const { options: asked } = await options("add", { ...bearer(me.token), ...web });
  expect(asked).not.toHaveProperty("authenticatorSelection.authenticatorAttachment");
  const { phone, done } = await add(me.token, web.origin, web);
  expect(done).toMatchObject({ status: 200, json: { ok: true } });
  const { options: o, ticket } = await options("sign-in", web);
  const a = await call("/api/passkeys/sign-in", { ticket, response: await phone.signIn(o.challenge) }, { ...web, "x-tlt-client": "archive/web" });
  expect(a.json).toMatchObject({ email: "dana@example.com", userId: me.userId });

  // A preview may call, but its passkeys aren't taken.
  const preview = "https://pr-1.preview.example";
  expect((await add(me.token, preview, { origin: preview })).done).toMatchObject({ status: 400, json: { error: "passkey_failed" } });
});
