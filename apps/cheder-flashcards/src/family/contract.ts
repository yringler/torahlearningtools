// tlt-family.ts — the family-app contract, version 1. Keep byte-identical copies in each web app.
// Strict TS; no runtime dependencies. Everything here is ADVISORY to the shell (see 02-technical.md §3.3).

export const TLT_FAMILY_CONTRACT = 1 as const;

export type ToolId =
  | "byheart"
  | "flashcards"
  | "kidsstories"
  | "bedtimestories"
  | "storylibrary"
  | "shiurim"
  | "shiurimexplore"
  | "shiurimcollections";

export interface ByHeartSettings {
  /** "ask": normal child picker. "fixed": skip the picker; only this child (By Heart child id) can learn here. */
  readonly deviceChild: { readonly kind: "ask" } | { readonly kind: "fixed"; readonly childId: string };
  readonly guestAllowed: boolean;
  readonly libraryShown: boolean;
}

export interface FlashcardsSettings {
  /** Highest Word List number that is open; null = all open. */
  readonly listsOpenUpTo: number | null;
  /** Hide "New mix" on list tests. */
  readonly lockMix: boolean;
}

/** Settings per tool. Tools with no Tier-1 support get an empty object. */
export interface ToolSettingsMap {
  readonly byheart: ByHeartSettings;
  readonly flashcards: FlashcardsSettings;
  readonly kidsstories: Readonly<Record<string, never>>;
  readonly bedtimestories: Readonly<Record<string, never>>;
  readonly storylibrary: Readonly<Record<string, never>>;
  readonly shiurim: Readonly<Record<string, never>>;
  readonly shiurimexplore: Readonly<Record<string, never>>;
  readonly shiurimcollections: Readonly<Record<string, never>>;
}

export interface TimeState {
  /** null = no limit applies (neither the tool's nor the daily total). */
  readonly secondsLeft: number | null;
  /** True within the last 2 minutes. */
  readonly warning: boolean;
}

export interface TLTFamilyGlobal<T extends ToolId = ToolId> {
  readonly contract: typeof TLT_FAMILY_CONTRACT;
  readonly shell: { readonly platform: "ios" | "android"; readonly version: string };
  readonly tool: T;
  readonly settings: ToolSettingsMap[T];
  /** Latest pushed time state; null until the first push. */
  readonly time: TimeState | null;
  post(msg: ToShell): void;
}

/** Page → shell. Unknown types are ignored by the shell. */
export type ToShell =
  | { readonly type: "ready"; readonly contract: number; readonly supports: readonly string[] } // setting keys honored
  | { readonly type: "activity"; readonly text: string; readonly kind: "lesson" | "test" | "waiting" }
  | { readonly type: "busy"; readonly busy: boolean } // "not a good moment" (mid-test)
  | { readonly type: "parentNeeded"; readonly reason: "signIn" | "other" }
  | { readonly type: "children"; readonly children: readonly { readonly id: string; readonly name: string }[] }; // By Heart only

/** Shell → page, as `window` CustomEvent "tltfamily" with this as `detail`. */
export type FromShell =
  | { readonly type: "attached" } // late injection fallback (§3.1)
  | { readonly type: "time"; readonly time: TimeState }
  | { readonly type: "stopping" } // time's up screen goes up now; save
  | { readonly type: "parentResult"; readonly ok: boolean }; // answer to parentNeeded

declare global {
  interface Window {
    TLTFamily?: TLTFamilyGlobal;
  }
  interface WindowEventMap {
    tltfamily: CustomEvent<FromShell>;
  }
}

/** The global for `tool`, or null outside the app / for a different tool / an incompatible contract. */
export function getTLTFamily<T extends ToolId>(tool: T, w: Window = window): TLTFamilyGlobal<T> | null {
  const g = w.TLTFamily;
  if (!g || g.tool !== tool || g.contract !== TLT_FAMILY_CONTRACT) return null;
  return g as TLTFamilyGlobal<T>;
}

/** Calls `cb` once with the global, now (usual) or when the shell attaches late. Never outside the app. */
export function onTLTFamily<T extends ToolId>(tool: T, cb: (g: TLTFamilyGlobal<T>) => void, w: Window = window): void {
  const now = getTLTFamily(tool, w);
  if (now) return void cb(now);
  const onEvent = (e: CustomEvent<FromShell>): void => {
    if (e.detail.type !== "attached") return;
    const g = getTLTFamily(tool, w);
    if (g) { w.removeEventListener("tltfamily", onEvent); cb(g); }
  };
  w.addEventListener("tltfamily", onEvent);
}
