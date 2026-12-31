export class HttpError extends Error {
  constructor(
    readonly status: 400 | 401 | 403 | 404 | 413 | 429 | 502 | 503,
    readonly code: string,
    readonly extra: Record<string, unknown> = {},
  ) {
    super(code);
  }
}

const list = (text: string): string[] =>
  text
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);

/** The web apps of `allowed` that may use passkeys: those named in full. (A browser lets only those of the passkeys' domain.) */
export const webApps = (allowed: string): string[] => list(allowed).filter((entry) => !entry.includes("*"));

/** Whether `origin` is one of `allowed`; a "*" there stands for one host label. */
export function originAllowed(origin: string, allowed: string): boolean {
  return list(allowed).some((entry) => {
    if (!entry.includes("*")) return entry === origin;
    const [before = "", after = ""] = entry.split("*");
    const middle = origin.slice(before.length, origin.length - after.length);
    return (
      origin.length > before.length + after.length &&
      origin.startsWith(before) &&
      origin.endsWith(after) &&
      /^[a-z0-9-]+$/.test(middle)
    );
  });
}
