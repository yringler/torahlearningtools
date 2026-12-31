export interface Env {
  DB: D1Database;
  ASSETS: Fetcher;
  /** This Worker's public origin: links in emails, the cookie, origin checks. */
  BASE_URL: string;
  /** The parent domain whose sites share the sign-in cookie; "" for this host only. */
  COOKIE_DOMAIN: string;
  /** The cookies' first word: staging's shares the domain with the real one, and must not be taken for it. */
  COOKIE_PREFIX: string;
  /** The domain passkeys are for; "" for this host. Changing it loses every passkey. */
  PASSKEY_DOMAIN: string;
  /** Other web origins whose pages may sign in here, comma-separated ("*" for one label: https://*.example.dev). */
  APP_ORIGINS: string;
  EMAIL_FROM: string;
  CONTACT_EMAIL: string;
  /** Most emails sent in a day, over everyone: protects the shared Resend quota. */
  MAX_EMAILS_PER_DAY: string;
  /** Secrets. Without RESEND_API_KEY only localhost works: it prints its emails. */
  AUTH_SECRET: string;
  RESEND_API_KEY?: string;
  /** The address that a store's reviewers sign in with, by a code that never changes (review.ts); "" for none. */
  REVIEW_EMAIL: string;
  /** Secret: that code, six digits. Without it the address is like any other. */
  REVIEW_CODE?: string;
}
