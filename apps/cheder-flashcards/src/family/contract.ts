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

/** The shiurim tools (the Chassidus Shiurim Archive, Explore, Collections): what the parent allows for audio. */
export interface ShiurimSettings {
  /** Classes may be downloaded for offline listening. */
  readonly downloads: boolean;
  /** Audio keeps playing on Home, with the screen off or with the app in the background (it counts as this tool's time). */
  readonly backgroundAudio: boolean;
}

/** Settings per tool. Tools with no Tier-1 support get an empty object. */
export interface ToolSettingsMap {
  readonly byheart: ByHeartSettings;
  readonly flashcards: FlashcardsSettings;
  readonly kidsstories: Readonly<Record<string, never>>;
  readonly bedtimestories: Readonly<Record<string, never>>;
  readonly storylibrary: Readonly<Record<string, never>>;
  readonly shiurim: ShiurimSettings;
  readonly shiurimexplore: ShiurimSettings;
  readonly shiurimcollections: ShiurimSettings;
}

export interface TimeState {
  /** null = no limit applies (neither the tool's nor the daily total). */
  readonly secondsLeft: number | null;
  /** True within the last 2 minutes. */
  readonly warning: boolean;
}

/**
 * One recording for the app's native player and downloads (02-technical.md §3.6). The app accepts only `https:`
 * sources on the audio hosts it ships with, and reads the rest as display text.
 */
export interface AudioTrack {
  /** The recording's id on its site (at most 100 characters); downloads are keyed by it. */
  readonly id: string;
  readonly title: string;
  /** Speaker (lock screen and the Downloads screen group by it). */
  readonly artist?: string;
  /** Class or series. */
  readonly album?: string;
  /** Seconds, from the data; the file's own duration wins once known. */
  readonly duration?: number | null;
  /** Files to try in order (the first that downloads or plays is used). */
  readonly sources: readonly { readonly url: string; readonly mime?: string }[];
  /** The page to reopen from the Downloads screen (an https URL on the tool's own hosts). */
  readonly page?: string;
}

export type AudioPlayerState = "idle" | "loading" | "playing" | "paused" | "ended" | "error";

export interface AudioDownload {
  readonly id: string;
  readonly status: "queued" | "downloading" | "done" | "failed";
  /** 0–1 while downloading when the size is known, else null. */
  readonly progress: number | null;
}

/** Present on `TLTFamily.audio` when the app plays this tool's audio natively. */
export interface TLTAudio {
  readonly version: 1;
}

export interface TLTFamilyGlobal<T extends ToolId = ToolId> {
  readonly contract: typeof TLT_FAMILY_CONTRACT;
  readonly shell: { readonly platform: "ios" | "android"; readonly version: string };
  readonly tool: T;
  readonly settings: ToolSettingsMap[T];
  /** Latest pushed time state; null until the first push. */
  readonly time: TimeState | null;
  /** Native audio (the shiurim tools, in app versions that have it). Absent elsewhere: play with <audio> as usual. */
  readonly audio?: TLTAudio;
  post(msg: ToShell): void;
}

/** Page → shell. Unknown types are ignored by the shell. */
export type ToShell =
  | { readonly type: "ready"; readonly contract: number; readonly supports: readonly string[] } // setting keys honored
  | { readonly type: "activity"; readonly text: string; readonly kind: "lesson" | "test" | "waiting" }
  | { readonly type: "busy"; readonly busy: boolean } // "not a good moment" (mid-test)
  | { readonly type: "parentNeeded"; readonly reason: "signIn" | "other" }
  | { readonly type: "children"; readonly children: readonly { readonly id: string; readonly name: string }[] } // By Heart only
  // Native audio (TLTFamily.audio). `session` is the page's own id for one player; the app answers with audio.player.
  | {
      readonly type: "audio.load"; readonly session: string; readonly track: AudioTrack;
      readonly url: string; readonly start: number; readonly rate: number; readonly autoplay: boolean;
    }
  | {
      readonly type: "audio.control"; readonly session: string;
      readonly action: "play" | "pause" | "seek" | "rate" | "stop"; readonly value?: number;
    }
  | { readonly type: "audio.download"; readonly track: AudioTrack } // needs settings.downloads
  | { readonly type: "audio.remove"; readonly id: string }
  | { readonly type: "audio.query" }; // asks for audio.downloads now

/** Shell → page, as `window` CustomEvent "tltfamily" with this as `detail`. */
export type FromShell =
  | { readonly type: "attached" } // late injection fallback (§3.1)
  | { readonly type: "time"; readonly time: TimeState }
  | { readonly type: "stopping" } // time's up screen goes up now; save
  | { readonly type: "parentResult"; readonly ok: boolean } // answer to parentNeeded
  // The native player's state for one session: on every change and about once a second while playing. A session
  // that another player (or the app) has replaced gets "idle".
  | {
      readonly type: "audio.player"; readonly session: string; readonly id: string; readonly state: AudioPlayerState;
      readonly position: number; readonly duration: number | null; readonly rate: number;
      /** Playing a downloaded file. */
      readonly local: boolean;
    }
  // Every download the app holds for this device, after each change, on page load and on audio.query.
  | { readonly type: "audio.downloads"; readonly items: readonly AudioDownload[] };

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
