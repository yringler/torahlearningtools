import type { D1Migration } from "@cloudflare/vitest-plugin";
import type { Env } from "../src/env";

declare global {
  namespace Cloudflare {
    interface Env extends AccountsEnv {
      TEST_MIGRATIONS: D1Migration[];
    }
  }
}
type AccountsEnv = Env;
