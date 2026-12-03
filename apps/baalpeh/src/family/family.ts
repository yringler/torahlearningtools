// The family app (docs/family-app): what By Heart does when it runs inside the app's WebView. Pure decisions plus a
// tiny store; the React hooks are in useFamily.ts.
//
// Outside the app (no window.TLTFamily for "byheart", or another contract version) every decision here returns
// today's behavior and nothing is ever posted. The settings only narrow what the page shows; no server trusts them
// (02-technical.md §3.3).
import type { AuthRequestBody, SignInAs } from "../../shared/api";
import { onTLTFamily, TLT_FAMILY_CONTRACT } from "./contract";
import type { ByHeartSettings, FromShell, TLTFamilyGlobal, ToShell } from "./contract";

/** Today's behavior: ask who's learning, guest mode and the library shown. */
export const DEFAULT_SETTINGS: ByHeartSettings = { deviceChild: { kind: "ask" }, guestAllowed: true, libraryShown: true };

/** The setting keys By Heart honors (sent in `ready`). */
export const SUPPORTS: readonly string[] = ["deviceChild", "guestAllowed", "libraryShown"];

export interface ByHeartFamily {
  /** Inside the family app (the global is here, for this tool and contract). */
  readonly inApp: boolean;
  readonly settings: ByHeartSettings;
  /** Posts to the app. A no-op outside it; never throws. */
  post(msg: ToShell): void;
}

export const OUTSIDE_APP: ByHeartFamily = { inApp: false, settings: DEFAULT_SETTINGS, post: () => undefined };

/** The parent's settings, checked field by field: anything malformed reads as its default. */
export function normalizeSettings(raw: unknown): ByHeartSettings {
  if (typeof raw !== "object" || raw === null) return DEFAULT_SETTINGS;
  const r = raw as Record<string, unknown>;
  const dc = r["deviceChild"];
  let deviceChild: ByHeartSettings["deviceChild"] = { kind: "ask" };
  if (typeof dc === "object" && dc !== null) {
    const d = dc as Record<string, unknown>;
    const id = d["childId"];
    if (d["kind"] === "fixed" && typeof id === "string" && id !== "") deviceChild = { kind: "fixed", childId: id };
  }
  return { deviceChild, guestAllowed: r["guestAllowed"] !== false, libraryShown: r["libraryShown"] !== false };
}

export function familyFrom(g: TLTFamilyGlobal<"byheart">): ByHeartFamily {
  return {
    inApp: true,
    settings: normalizeSettings(g.settings),
    post: (msg) => {
      try {
        g.post(msg);
      } catch {
        // The app is advisory; never let it break the page.
      }
    },
  };
}

/** The current family state, with change notification (for useSyncExternalStore). */
export interface FamilyStore {
  get(): ByHeartFamily;
  subscribe(cb: () => void): () => void;
  /** Reads the global now, or when the app attaches late; says `ready` once attached. */
  connect(w: Window): void;
}

export function createFamilyStore(): FamilyStore {
  let current = OUTSIDE_APP;
  let connected = false;
  const listeners = new Set<() => void>();
  return {
    get: () => current,
    subscribe(cb) {
      listeners.add(cb);
      return () => void listeners.delete(cb);
    },
    connect(w) {
      if (connected) return;
      connected = true;
      onTLTFamily("byheart", (g) => {
        current = familyFrom(g);
        current.post({ type: "ready", contract: TLT_FAMILY_CONTRACT, supports: SUPPORTS });
        for (const cb of listeners) cb();
      }, w);
    },
  };
}

/** The page's one store. App.tsx connects it before the first render. */
export const byHeartFamily: FamilyStore = createFamilyStore();
export const getFamily = (): ByHeartFamily => byHeartFamily.get();

// ---------- Guest mode ----------

export const guestAllowed = (f: ByHeartFamily): boolean => f.settings.guestAllowed;

// ---------- Library ----------

export const libraryShown = (f: ByHeartFamily): boolean => f.settings.libraryShown;

/** What the library context provides: the opener, or null when the parent hid the library (no entry anywhere). */
export function libraryOpener<T>(open: T, f: ByHeartFamily): T | null {
  return libraryShown(f) ? open : null;
}

/** Whether a /library URL opens the library; otherwise it falls back to the normal shell. */
export function opensLibraryPath(isLibraryPath: boolean, f: ByHeartFamily): boolean {
  return isLibraryPath && libraryShown(f);
}

// ---------- "This device is for" ----------

export function fixedChildId(f: ByHeartFamily): string | null {
  return f.settings.deviceChild.kind === "fixed" ? f.settings.deviceChild.childId : null;
}

export type FixedChildView =
  /** Not fixed: the normal "Who's learning?" picker. */
  | { kind: "ask" }
  /** Skip the picker: this child learns here. */
  | { kind: "child"; id: string }
  /** Fixed, but the account's children aren't loaded yet. */
  | { kind: "loading" }
  /** Fixed to a child this account doesn't have: "Ask a parent". */
  | { kind: "missing" };

export function fixedChildView(f: ByHeartFamily, profiles: readonly { id: string }[], loaded: boolean): FixedChildView {
  const id = fixedChildId(f);
  if (id === null) return { kind: "ask" };
  if (profiles.some((p) => p.id === id)) return { kind: "child", id };
  return loaded ? { kind: "missing" } : { kind: "loading" };
}

/**
 * Where the signed-in learner app really goes, given the screen it asked for: a fixed child never sees the picker or
 * another child's screens (their Home instead), and a hidden guest mode never opens.
 */
export function screenRedirect(screen: { s: string; id?: string }, fixed: FixedChildView, guestOk: boolean): "keep" | "picker" | { home: string } {
  const fixedId = fixed.kind === "child" ? fixed.id : null;
  if (screen.s === "guest") {
    if (guestOk) return "keep";
    return fixedId !== null ? { home: fixedId } : "picker";
  }
  if (fixedId !== null && (screen.s === "profiles" || (screen.id !== undefined && screen.id !== fixedId))) return { home: fixedId };
  return "keep";
}

// ---------- Children (for the parent area's "This device is for" picker) ----------

export function childrenMessage(profiles: readonly { id: string; name: string }[]): Extract<ToShell, { type: "children" }> {
  return { type: "children", children: profiles.map((p) => ({ id: p.id, name: p.name })) };
}

/** Identifies the list as the app sees it: a change of this key means "post children again". */
export const childrenKey = (profiles: readonly { id: string; name: string }[]): string =>
  JSON.stringify(profiles.map((p) => [p.id, p.name]));

// ---------- Things that make no sense inside the app ----------

/** The possible-future-pricing note (no purchases in the Kids app). */
export const showPricing = (f: ByHeartFamily): boolean => !f.inApp;
/** The Google Play pointer (an outbound store link). */
export const showAndroidApp = (f: ByHeartFamily): boolean => !f.inApp;
/** Turnstile is a third-party script: never loaded inside the app. */
export const mayLoadTurnstile = (f: ByHeartFamily): boolean => !f.inApp;

// ---------- Sign-in inside the app ----------

/**
 * Sign-in forms inside the app are a parent step: the form asks the app for the parent PIN first.
 * - "open": outside the app; the form as today (with Turnstile).
 * - "waiting": "Ask a grown-up to sign in", after posting parentNeeded{signIn}.
 * - "ok": the app said the PIN was right; the form without Turnstile.
 */
export type SignInGate = "open" | "waiting" | "ok";

export const initialSignInGate = (f: ByHeartFamily): SignInGate => (f.inApp ? "waiting" : "open");

export const SIGN_IN_NEEDED: ToShell = { type: "parentNeeded", reason: "signIn" };

/** The gate after a message from the app. Only `parentResult{ok:true}` while waiting opens it. */
export function signInGateAfter(gate: SignInGate, msg: FromShell | null | undefined): SignInGate {
  if (gate === "waiting" && msg?.type === "parentResult" && msg.ok === true) return "ok";
  return gate;
}

/** The family app attached after the form was shown: ask for the PIN like any in-app form. */
export function signInGateOnAttach(gate: SignInGate, f: ByHeartFamily): SignInGate {
  return gate === "open" && f.inApp ? "waiting" : gate;
}

/**
 * POST /api/auth/request's body, or null when the form can't be sent yet.
 * Outside the app it needs the Turnstile token; inside, once the gate is open, it goes without one.
 */
export function signInRequestBody(email: string, as: SignInAs, gate: SignInGate, token: string | null): AuthRequestBody | null {
  if (gate === "ok") return { email, as };
  if (gate === "open" && token) return { email, turnstileToken: token, as };
  return null;
}
