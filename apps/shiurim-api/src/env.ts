export interface Person {
  id: string;
  email: string;
}

/** The accounts Worker's entrypoint (apps/accounts/src/index.ts). */
export interface AccountsService {
  whoIs(credentials: { authorization?: string | null; cookie?: string | null }): Promise<Person | null>;
  deletedSince(since: number): Promise<{ id: string; at: number }[]>;
}

export interface Env {
  DB: D1Database;
  ACCOUNTS: AccountsService;
  RATE: RateLimit;
  /** The web origins whose pages may call, comma-separated; "*" stands for one host label. */
  APP_ORIGINS: string;
}
