/**
 * Hand-written validators for every request body (§7.3). Validated values are rebuilt from scratch,
 * so unknown extra properties are dropped and the raw input is never re-serialized.
 */
import {
  FAMILY,
  SYNC_LIMITS,
  type AuthRequestBody,
  type FamilyLinkConfirmBody,
  type FamilyLinkStartBody,
  type FamilyNoticeBody,
  type FamilyRecoverConfirmBody,
  type FamilyRecoverStartBody,
  type ChildMeta,
  type ChildRow,
  type ChildSettings,
  type DeleteAccountBody,
  type Grade,
  type LearningEvent,
  type LearningEventBody,
  type MishnahProgressData,
  type MishnahState,
  type PerekProgressData,
  type PerekTestRequestBody,
  type PerekTestTokenBody,
  type ReciteTask,
  type RecordRow,
  type ReviewItemData,
  type PinBody,
  type PinResetBody,
  type SetPinBody,
  type SetVerificationsBody,
  type SignInAs,
  type SyncRequest,
  type VerifyCodeBody,
  type VerifyLinkBody,
} from "../../shared/api";
import { isLibraryPlace, isMasechtaId, parseProgressKey } from "../../shared/progressKey";
import { masechtaText, perakimCount } from "./text";

export type Result<T> = { ok: true; value: T } | { ok: false; message: string; tooLarge?: true };

class Invalid extends Error {
  constructor(
    message: string,
    readonly tooLarge = false,
  ) {
    super(message);
  }
}

function run<T>(fn: () => T): Result<T> {
  try {
    return { ok: true, value: fn() };
  } catch (err) {
    if (err instanceof Invalid) return err.tooLarge ? { ok: false, message: err.message, tooLarge: true } : { ok: false, message: err.message };
    throw err;
  }
}

// ───────────── primitives ─────────────

type Obj = Record<string, unknown>;

function obj(v: unknown, path: string): Obj {
  if (typeof v !== "object" || v === null || Array.isArray(v)) throw new Invalid(`${path} must be an object`);
  return v as Obj;
}

function str(v: unknown, path: string): string {
  if (typeof v !== "string") throw new Invalid(`${path} must be a string`);
  return v;
}

function bool(v: unknown, path: string): boolean {
  if (typeof v !== "boolean") throw new Invalid(`${path} must be a boolean`);
  return v;
}

function int(v: unknown, path: string, min: number, max: number): number {
  if (typeof v !== "number" || !Number.isInteger(v) || v < min || v > max) {
    throw new Invalid(`${path} must be an integer in ${min}..${max}`);
  }
  return v;
}

function intOrNull(v: unknown, path: string, min: number, max: number): number | null {
  return v === null ? null : int(v, path, min, max);
}

function num(v: unknown, path: string, min: number, max: number): number {
  if (typeof v !== "number" || !Number.isFinite(v) || v < min || v > max) {
    throw new Invalid(`${path} must be a number in ${min}..${max}`);
  }
  return v;
}

function oneOf<T extends string>(v: unknown, path: string, allowed: readonly T[]): T {
  if (typeof v !== "string" || !(allowed as readonly string[]).includes(v)) {
    throw new Invalid(`${path} must be one of ${allowed.join(", ")}`);
  }
  return v as T;
}

function arr(v: unknown, path: string): unknown[] {
  if (!Array.isArray(v)) throw new Invalid(`${path} must be an array`);
  return v;
}

const ID_RE = /^[A-Za-z0-9_-]{8,64}$/;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/** Epoch-ms timestamps: integers in (0, 1e13). */
function ms(v: unknown, path: string): number {
  return int(v, path, 1, 1e13 - 1);
}

function id(v: unknown, path: string): string {
  const s = str(v, path);
  if (!ID_RE.test(s)) throw new Invalid(`${path} is not a valid id`);
  return s;
}

function isoDate(v: unknown, path: string): string {
  const s = str(v, path);
  if (!DATE_RE.test(s)) throw new Invalid(`${path} must be yyyy-mm-dd`);
  return s;
}

function chars(s: string): number {
  return Array.from(s).length;
}

function byteSize(v: unknown): number {
  return new TextEncoder().encode(JSON.stringify(v) ?? "").byteLength;
}

function itemSize(v: unknown, path: string): void {
  if (byteSize(v) > SYNC_LIMITS.MAX_ITEM_BYTES) throw new Invalid(`${path} is larger than ${SYNC_LIMITS.MAX_ITEM_BYTES} bytes`);
}

const RECITE_TASKS: readonly ReciteTask[] = ["learn", "chain", "detour", "practice", "review-m", "perek-chain", "review-p", "pre-test"];
const GRADES: readonly Grade[] = ["pass", "help", "notyet"];
const STATES: readonly MishnahState[] = ["new", "learning", "known", "solid"];

// ───────────── auth ─────────────

/** Trimmed, NFC, lowercased, ≤ 254 chars, simple shape check. */
export function normalizeEmail(v: unknown): string | null {
  if (typeof v !== "string") return null;
  const e = v.trim().normalize("NFC").toLowerCase();
  if (e.length === 0 || e.length > 254 || !EMAIL_RE.test(e)) return null;
  return e;
}

function email(v: unknown, path: string): string {
  const e = normalizeEmail(v);
  if (e === null) throw new Invalid(`${path} is not a valid email address`);
  return e;
}

/** `as`: absent means learner (old SPAs). */
function signInAs(v: unknown): SignInAs {
  return v === undefined ? "learner" : oneOf(v, "as", ["learner", "parent"]);
}

/**
 * `turnstileToken` may be absent (the tokenless lane, docs/family-app/02-technical.md §6); when present it must be a
 * non-empty string of at most 2048 characters, and the route still verifies it.
 */
export function validateAuthRequest(body: unknown): Result<AuthRequestBody & { as: SignInAs }> {
  return run(() => {
    const o = obj(body, "body");
    const out: AuthRequestBody & { as: SignInAs } = { email: email(o.email, "email"), as: signInAs(o.as) };
    if (o.turnstileToken !== undefined) {
      const turnstileToken = str(o.turnstileToken, "turnstileToken");
      if (turnstileToken.length === 0 || turnstileToken.length > 2048) throw new Invalid("turnstileToken is invalid");
      out.turnstileToken = turnstileToken;
    }
    return out;
  });
}

const TOKEN_RE = /^[A-Za-z0-9_-]{20,128}$/;

function token(v: unknown): string {
  const t = str(v, "token");
  if (!TOKEN_RE.test(t)) throw new Invalid("token is invalid");
  return t;
}

/** `{ token }` from an emailed link (sign-in, perek test or PIN reset). Other fields are dropped. */
export function validateToken(body: unknown): Result<{ token: string }> {
  return run(() => ({ token: token(obj(body, "body").token) }));
}

/** `{ token, pin? }` for the perek-test routes; `pin` is used by confirm only. */
export function validatePerekTestToken(body: unknown): Result<PerekTestTokenBody> {
  return run(() => {
    const o = obj(body, "body");
    const out: PerekTestTokenBody = { token: token(o.token) };
    if (o.pin !== undefined) out.pin = pin(o.pin);
    return out;
  });
}

// ───────────── parent PIN ─────────────

const PIN_RE = /^[0-9]{4}$/;
const TZ_RE = /^[A-Za-z0-9_+\-/]{1,64}$/;

function pin(v: unknown): string {
  if (typeof v !== "string" || !PIN_RE.test(v)) throw new Invalid("The PIN must be 4 digits.");
  return v;
}

/** An IANA zone name for display only: a malformed or unknown one is dropped (the email then says UTC). */
function tz(v: unknown): string | undefined {
  if (typeof v !== "string" || !TZ_RE.test(v)) return undefined;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: v });
    return v;
  } catch {
    return undefined;
  }
}

export function validatePin(body: unknown): Result<PinBody> {
  return run(() => ({ pin: pin(obj(body, "body").pin) }));
}

export function validateSetPin(body: unknown): Result<SetPinBody> {
  return run(() => {
    const o = obj(body, "body");
    const out: SetPinBody = { pin: pin(o.pin) };
    const z = tz(o.tz);
    if (z !== undefined) out.tz = z;
    return out;
  });
}

export function validatePinReset(body: unknown): Result<PinResetBody> {
  return run(() => {
    const o = obj(body, "body");
    const out: PinResetBody = { token: token(o.token), pin: pin(o.pin) };
    const z = tz(o.tz);
    if (z !== undefined) out.tz = z;
    return out;
  });
}

/** 1..30 distinct perakim, each in 1..perakimCount(masechta), of a known masechta. Perakim come back sorted. */
export function validateSetVerifications(body: unknown): Result<SetVerificationsBody> {
  return run(() => {
    const o = obj(body, "body");
    const masechta = str(o.masechta, "masechta");
    if (!masechtaText(masechta)) throw new Invalid("masechta is unknown");
    const n = perakimCount(masechta);
    const list = arr(o.perakim, "perakim");
    if (list.length < 1 || list.length > 30) throw new Invalid("perakim must have 1..30 entries");
    const perakim = list.map((p, i) => int(p, `perakim[${i}]`, 1, n));
    if (new Set(perakim).size !== perakim.length) throw new Invalid("perakim must be distinct");
    return { masechta, perakim: perakim.sort((a, b) => a - b), verified: bool(o.verified, "verified") };
  });
}

export function validateVerifyLink(body: unknown): Result<VerifyLinkBody> {
  return validateToken(body);
}

export function validateVerifyCode(body: unknown): Result<Required<VerifyCodeBody>> {
  return run(() => {
    const o = obj(body, "body");
    const code = str(o.code, "code").replace(/\s+/g, "");
    if (!/^\d{6}$/.test(code)) throw new Invalid("code must be 6 digits");
    return { email: email(o.email, "email"), code, as: signInAs(o.as) };
  });
}

export function validateDeleteAccount(body: unknown): Result<DeleteAccountBody> {
  return run(() => ({ email: email(obj(body, "body").email, "email") }));
}

// ───────────── perek tests ─────────────

export function validatePerekTestRequest(body: unknown): Result<PerekTestRequestBody> {
  return run(() => {
    const o = obj(body, "body");
    const childId = id(o.childId, "childId");
    const masechta = str(o.masechta, "masechta");
    const n = perakimCount(masechta);
    if (n === 0) throw new Invalid("masechta is unknown");
    return { childId, masechta, perek: int(o.perek, "perek", 1, n) };
  });
}

// ───────────── sync ─────────────

/** A catalog id by format only (shared/progressKey.ts); the Worker never checks it against a list of masechtos. */
function masechtaId(v: unknown, path: string): string {
  if (!isMasechtaId(v)) throw new Invalid(`${path} must be a masechta id`);
  return v;
}

function settings(v: unknown, path: string): ChildSettings {
  const o = obj(v, path);
  // `dailyMinutes` (the old always-on session length) is retired. Older clients still send it; it is dropped.
  const out: ChildSettings = { fontScale: num(o.fontScale, `${path}.fontScale`, 0.5, 3) };
  if (o.breakMinutes !== undefined) out.breakMinutes = int(o.breakMinutes, `${path}.breakMinutes`, 1, 180);
  if (o.meaningView !== undefined) out.meaningView = oneOf(o.meaningView, `${path}.meaningView`, ["simple", "steinsaltz"]);
  if (o.lastMasechta !== undefined) out.lastMasechta = masechtaId(o.lastMasechta, `${path}.lastMasechta`);
  if (o.libraryPlace !== undefined) {
    if (!isLibraryPlace(o.libraryPlace)) throw new Invalid(`${path}.libraryPlace must be "<masechta>/<perek>/<mishnah>"`);
    out.libraryPlace = o.libraryPlace;
  }
  return out;
}

export function childMeta(v: unknown, path: string): ChildMeta {
  itemSize(v, path);
  const o = obj(v, path);
  const name = str(o.name, `${path}.name`).trim();
  if (chars(name) < 1 || chars(name) > 40) throw new Invalid(`${path}.name must be 1..40 characters`);
  const color = str(o.color, `${path}.color`);
  if (!/^#[0-9a-fA-F]{6}$/.test(color)) throw new Invalid(`${path}.color must be #rrggbb`);
  const emoji = str(o.emoji, `${path}.emoji`);
  if (chars(emoji) < 1 || chars(emoji) > 16) throw new Invalid(`${path}.emoji must be 1..16 characters`);
  return { name, color, emoji, settings: settings(o.settings, `${path}.settings`), sort: int(o.sort, `${path}.sort`, 0, 999) };
}

function childRow(v: unknown, path: string): ChildRow {
  const o = obj(v, path);
  return {
    id: id(o.id, `${path}.id`),
    updatedAt: ms(o.updatedAt, `${path}.updatedAt`),
    deleted: bool(o.deleted, `${path}.deleted`),
    meta: childMeta(o.meta, `${path}.meta`),
  };
}

function review(v: unknown, path: string): ReviewItemData {
  const o = obj(v, path);
  return {
    box: int(o.box, `${path}.box`, 0, 20),
    due: isoDate(o.due, `${path}.due`),
    passes: int(o.passes, `${path}.passes`, 0, 1_000_000),
  };
}

function mishnahData(v: unknown, path: string): MishnahProgressData {
  const o = obj(v, path);
  const failsIn = obj(o.fails, `${path}.fails`);
  const keys = Object.keys(failsIn);
  if (keys.length > 200) throw new Invalid(`${path}.fails has too many entries`);
  const fails: Record<string, number> = {};
  for (const k of keys) {
    if (k.length > 64) throw new Invalid(`${path}.fails key too long`);
    fails[k] = int(failsIn[k], `${path}.fails.${k}`, 0, 1_000_000);
  }
  const out: MishnahProgressData = {
    stepIndex: int(o.stepIndex, `${path}.stepIndex`, 0, 10_000),
    state: oneOf(o.state, `${path}.state`, STATES),
    fails,
  };
  if (o.review !== undefined) out.review = review(o.review, `${path}.review`);
  return out;
}

function perekData(v: unknown, path: string): PerekProgressData {
  const o = obj(v, path);
  const out: PerekProgressData = {
    chainedThrough: int(o.chainedThrough, `${path}.chainedThrough`, 0, 999),
    complete: bool(o.complete, `${path}.complete`),
  };
  if (o.review !== undefined) out.review = review(o.review, `${path}.review`);
  if (o.chains !== undefined) out.chains = chains(o.chains, `${path}.chains`);
  return out;
}

const CHAIN_RE = /^(\d{1,3})-(\d{1,3})$/;
const MAX_CHAINS = 64;

/** Passed perek build-up ranges: "from-to" strings with 1 <= from <= to (docs/PEREK_BUILDUP.md §9). */
function chains(v: unknown, path: string): string[] {
  const list = arr(v, path);
  if (list.length > MAX_CHAINS) throw new Invalid(`${path} has too many entries`);
  return list.map((k, i) => {
    const m = typeof k === "string" ? CHAIN_RE.exec(k) : null;
    const from = m ? Number(m[1]) : 0;
    const to = m ? Number(m[2]) : 0;
    if (!m || from < 1 || from > to) throw new Invalid(`${path}[${i}] must be "from-to" with 1 <= from <= to`);
    return k as string;
  });
}

function recordRow(v: unknown, path: string): RecordRow {
  const o = obj(v, path);
  itemSize(o.data, `${path}.data`);
  const childId = id(o.childId, `${path}.childId`);
  const updatedAt = ms(o.updatedAt, `${path}.updatedAt`);
  const key = str(o.key, `${path}.key`);
  switch (o.kind) {
    case "m":
      if (!parseProgressKey("m", key)) throw new Invalid(`${path}.key must be "perek:mishnah" or "masechta/perek:mishnah"`);
      return { kind: "m", childId, updatedAt, key, data: mishnahData(o.data, `${path}.data`) };
    case "p":
      if (!parseProgressKey("p", key)) throw new Invalid(`${path}.key must be "perek" or "masechta/perek"`);
      return { kind: "p", childId, updatedAt, key, data: perekData(o.data, `${path}.data`) };
    case "d":
      if (!DATE_RE.test(key)) throw new Invalid(`${path}.key must be yyyy-mm-dd`);
      if (Object.keys(obj(o.data, `${path}.data`)).length !== 0) throw new Invalid(`${path}.data must be {}`);
      return { kind: "d", childId, updatedAt, key, data: {} };
    default:
      throw new Invalid(`${path}.kind must be m, p or d`);
  }
}

/** The event body, rebuilt, with the optional `masechta` (absent = Berakhot) carried through. */
function eventBody(o: Obj, path: string): LearningEventBody {
  const body = eventFields(o, path);
  if (o.masechta !== undefined) body.masechta = masechtaId(o.masechta, `${path}.masechta`);
  return body;
}

function eventFields(o: Obj, path: string): LearningEventBody {
  switch (o.type) {
    case "recite": {
      const out: LearningEventBody = {
        type: "recite",
        task: oneOf(o.task, `${path}.task`, RECITE_TASKS),
        perek: int(o.perek, `${path}.perek`, 0, 999),
        mishnah: intOrNull(o.mishnah, `${path}.mishnah`, 0, 999),
        step: intOrNull(o.step, `${path}.step`, 0, 999),
        grade: oneOf(o.grade, `${path}.grade`, GRADES),
        peeks: int(o.peeks, `${path}.peeks`, 0, 10_000),
        ms: int(o.ms, `${path}.ms`, 0, 10_800_000),
      };
      // Perek-level recites name the mishnah range said (optional; older events have none).
      if (o.from !== undefined) out.from = int(o.from, `${path}.from`, 1, 999);
      if (o.to !== undefined) out.to = int(o.to, `${path}.to`, 1, 999);
      if (out.from !== undefined && out.to !== undefined && out.from > out.to) throw new Invalid(`${path}.from must be <= ${path}.to`);
      return out;
    }
    case "check": {
      const slipped = arr(o.slipped, `${path}.slipped`);
      if (slipped.length > 200) throw new Invalid(`${path}.slipped has too many entries`);
      return {
        type: "check",
        scope: oneOf(o.scope, `${path}.scope`, ["mishnah", "chain", "review-p"]),
        perek: int(o.perek, `${path}.perek`, 0, 999),
        mishnah: intOrNull(o.mishnah, `${path}.mishnah`, 0, 999),
        through: intOrNull(o.through, `${path}.through`, 0, 999),
        grade: oneOf(o.grade, `${path}.grade`, GRADES),
        slipped: slipped.map((s, i) => int(s, `${path}.slipped[${i}]`, 0, 10_000)),
        slipWords: int(o.slipWords, `${path}.slipWords`, 0, 10_000),
      };
    }
    case "session":
      return {
        type: "session",
        startedAt: ms(o.startedAt, `${path}.startedAt`),
        ms: int(o.ms, `${path}.ms`, 0, 10_800_000),
        steps: int(o.steps, `${path}.steps`, 0, 10_000),
      };
    case "reset":
      return { type: "reset", perek: int(o.perek, `${path}.perek`, 0, 999), mishnah: int(o.mishnah, `${path}.mishnah`, 0, 999) };
    default:
      throw new Invalid(`${path}.type must be recite, check, session or reset`);
  }
}

function learningEvent(v: unknown, path: string): LearningEvent {
  itemSize(v, path);
  const o = obj(v, path);
  return {
    id: id(o.id, `${path}.id`),
    childId: id(o.childId, `${path}.childId`),
    at: ms(o.at, `${path}.at`),
    day: isoDate(o.day, `${path}.day`),
    ...eventBody(o, path),
  };
}

export function validateSync(body: unknown): Result<SyncRequest> {
  return run(() => {
    const o = obj(body, "body");
    const cursor = int(o.cursor, "cursor", 0, Number.MAX_SAFE_INTEGER);
    const children = arr(o.children, "children");
    const records = arr(o.records, "records");
    const events = arr(o.events, "events");
    if (children.length + records.length > SYNC_LIMITS.MAX_ROWS) {
      throw new Invalid(`At most ${SYNC_LIMITS.MAX_ROWS} children + records per sync`, true);
    }
    if (events.length > SYNC_LIMITS.MAX_EVENTS) throw new Invalid(`At most ${SYNC_LIMITS.MAX_EVENTS} events per sync`, true);
    return {
      cursor,
      children: children.map((c, i) => childRow(c, `children[${i}]`)),
      records: records.map((r, i) => recordRow(r, `records[${i}]`)),
      events: events.map((e, i) => learningEvent(e, `events[${i}]`)),
    };
  });
}

/** Query-string integer: undefined → fallback; otherwise must be an integer in range. */
export function queryInt(v: string | undefined, fallback: number, min: number, max: number): number | null {
  if (v === undefined || v === "") return fallback;
  if (!/^\d{1,16}$/.test(v)) return null;
  const n = Number(v);
  return n >= min && n <= max ? n : null;
}

// ───────────── family app (docs/family-app/04-parent-auth.md §6.2) ─────────────

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
/** Control characters, bidi marks, embeddings/overrides and isolates (as email/html.ts strips from names). */
const LABEL_UNSAFE = /[\p{Cc}\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/gu;

/** The app's installation id: a UUID, compared lowercased. */
function installId(v: unknown): string {
  const s = str(v, "installId").toLowerCase();
  if (!UUID_RE.test(s)) throw new Invalid("installId must be a UUID");
  return s;
}

/** Device label: control and bidi characters become spaces, whitespace collapses; 1..LABEL_MAX_LENGTH characters. */
function label(v: unknown): string {
  const s = str(v, "label").replace(LABEL_UNSAFE, " ").replace(/\s+/g, " ").trim();
  if (s.length === 0) throw new Invalid("label must not be empty");
  if (chars(s) > FAMILY.LABEL_MAX_LENGTH) throw new Invalid(`label must be at most ${FAMILY.LABEL_MAX_LENGTH} characters`);
  return s;
}

/** A 6-digit code; spaces are ignored ("123 456"). */
function familyCode(v: unknown): string {
  const code = str(v, "code").replace(/\s+/g, "");
  if (!/^\d{6}$/.test(code)) throw new Invalid(`code must be ${FAMILY.CODE_LENGTH} digits`);
  return code;
}

export function validateFamilyLinkStart(body: unknown): Result<FamilyLinkStartBody> {
  return run(() => {
    const o = obj(body, "body");
    return {
      email: email(o.email, "email"),
      installId: installId(o.installId),
      platform: oneOf(o.platform, "platform", ["ios", "android"]),
      label: label(o.label),
    };
  });
}

export function validateFamilyLinkConfirm(body: unknown): Result<FamilyLinkConfirmBody> {
  return run(() => {
    const o = obj(body, "body");
    return { email: email(o.email, "email"), installId: installId(o.installId), code: familyCode(o.code) };
  });
}

export function validateFamilyRecoverStart(body: unknown): Result<FamilyRecoverStartBody> {
  return run(() => {
    const o = obj(body, "body");
    const out: FamilyRecoverStartBody = {};
    const z = tz(o.tz);
    if (z !== undefined) out.tz = z;
    return out;
  });
}

export function validateFamilyRecoverConfirm(body: unknown): Result<FamilyRecoverConfirmBody> {
  return run(() => {
    const o = obj(body, "body");
    const out: FamilyRecoverConfirmBody = { code: familyCode(o.code) };
    const z = tz(o.tz);
    if (z !== undefined) out.tz = z;
    return out;
  });
}

/** `detail` is read only for pin_guessing (`wrongTries`, 1..1e6); anything else in it is dropped. */
export function validateFamilyNotice(body: unknown): Result<FamilyNoticeBody> {
  return run(() => {
    const o = obj(body, "body");
    const out: FamilyNoticeBody = { kind: oneOf(o.kind, "kind", ["pin_changed", "pin_guessing"]) };
    const z = tz(o.tz);
    if (z !== undefined) out.tz = z;
    if (out.kind === "pin_guessing" && o.detail !== undefined) {
      const d = obj(o.detail, "detail");
      if (d.wrongTries !== undefined) out.detail = { wrongTries: int(d.wrongTries, "detail.wrongTries", 1, 1_000_000) };
    }
    return out;
  });
}
