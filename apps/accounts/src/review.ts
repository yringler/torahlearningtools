import type { Env } from "./env";

/**
 * The code of the one account that Google's and Apple's reviewers sign in with; undefined for every other address. They
 * can't get an email of ours, and Google asks for a login that needs none. The account can do what any other can and no
 * more, and its codes have the same limits on tries.
 */
export function reviewCode(env: Env, email: string): string | undefined {
  const code = env.REVIEW_CODE;
  return env.REVIEW_EMAIL !== "" && email === env.REVIEW_EMAIL && code !== undefined && /^\d{6}$/.test(code) ? code : undefined;
}
