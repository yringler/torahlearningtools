/** Longer than any page of ours with a question of 300 letters in it; with it, a request still fits in what `/api/code` reads. */
const MOST = 3000;

/**
 * The page of one of our sites that someone signs in for, to go back to; null for anything else, for no other site is gone to.
 * Whoever reads one has to ask here again: it travels in links, which anyone can write.
 */
export function returnTo(given: unknown): URL | null {
  if (typeof given !== "string" || !URL.canParse(given)) return null;
  const to = new URL(given);
  const ours = to.protocol === "https:" && !to.port && !to.username && !to.password && /(^|\.)torahlearningtools\.com$/.test(to.hostname);
  return ours && to.href.length <= MOST ? to : null;
}
