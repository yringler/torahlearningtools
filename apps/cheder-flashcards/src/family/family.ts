// The family app (docs/family-app): what this site does when it runs inside the app's WebView.
// Outside the app (no window.TLTFamily), nothing here changes anything: the defaults below are today's behavior,
// and nothing is ever posted.
import { onTLTFamily, TLT_FAMILY_CONTRACT } from "./contract";
import type { FlashcardsSettings, TLTFamilyGlobal, ToShell } from "./contract";

/** Today's behavior: every list open, "New mix" shown. */
export const DEFAULT_SETTINGS: FlashcardsSettings = { listsOpenUpTo: null, lockMix: false };

/** The setting keys this site honors (sent in `ready`). */
export const SUPPORTS: readonly string[] = ["listsOpenUpTo", "lockMix"];

/** The parent's settings, checked: anything malformed reads as the default (fail open, like outside the app). */
export function normalizeSettings(raw: unknown): FlashcardsSettings {
  if (typeof raw !== "object" || raw === null) return DEFAULT_SETTINGS;
  const r = raw as Record<string, unknown>;
  const n = r["listsOpenUpTo"];
  return {
    listsOpenUpTo: typeof n === "number" && Number.isInteger(n) && n >= 1 ? n : null,
    lockMix: r["lockMix"] === true,
  };
}

/** Whether Word List `list` is open (its weeks can be learned and tested, and its test taken). */
export function isListOpen(list: number, s: FlashcardsSettings): boolean {
  return s.listsOpenUpTo === null || list <= s.listsOpenUpTo;
}

/** Whether the list test shows "New mix". */
export function showNewMix(s: FlashcardsSettings): boolean {
  return !s.lockMix;
}

export type ActivityKind = "lesson" | "test" | "waiting";

/** The site's link to the family app. Outside the app it is inert: default settings, and nothing is posted. */
export interface Family {
  /** True once the app's global is here (now, or after a late `attached`). */
  readonly inApp: boolean;
  readonly settings: FlashcardsSettings;
  /** For the parent's summary. */
  activity(text: string, kind: ActivityKind): void;
  /** "Not a good moment": true while a quiz is running. Repeats are not posted. */
  setBusy(busy: boolean): void;
}

/** Activity text without the bidi isolates the labels carry for the page (the shell lays its text out itself). */
export function plainLabel(label: string): string {
  return label.replace(/[⁦-⁩]/g, "");
}

/**
 * Connects to the family app. `onLateAttach` runs if the global arrives after this call (the shell's fallback
 * injection), so the page can redraw with the parent's settings.
 */
export function connectFamily(onLateAttach: () => void = () => undefined, w: Window = window): Family {
  let global: TLTFamilyGlobal<"flashcards"> | null = null;
  let settings = DEFAULT_SETTINGS;
  let busy = false;
  let connecting = true;

  const post = (msg: ToShell): void => {
    if (!global) return;
    try {
      global.post(msg);
    } catch {
      // The shell is advisory; never let it break the page.
    }
  };

  onTLTFamily(
    "flashcards",
    (g) => {
      global = g;
      settings = normalizeSettings(g.settings);
      post({ type: "ready", contract: TLT_FAMILY_CONTRACT, supports: SUPPORTS });
      if (busy) post({ type: "busy", busy: true });
      if (!connecting) onLateAttach();
    },
    w,
  );
  connecting = false;

  return {
    get inApp() {
      return global !== null;
    },
    get settings() {
      return settings;
    },
    activity(text, kind) {
      post({ type: "activity", text: plainLabel(text), kind });
    },
    setBusy(next) {
      if (next === busy) return;
      busy = next;
      post({ type: "busy", busy: next });
    },
  };
}
