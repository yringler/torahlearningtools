import { cloudflareTest, readD1Migrations } from "@cloudflare/vitest-plugin";
import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

const root = fileURLToPath(new URL(".", import.meta.url));

export default defineConfig({
  plugins: [
    cloudflareTest({
      wrangler: { configPath: `${root}wrangler.jsonc` },
      miniflare: {
        bindings: { TEST_MIGRATIONS: await readD1Migrations(`${root}migrations`), APP_ORIGINS: "https://app.example,https://*.preview.example" },
        // Stands in for the accounts Worker: the token "a" is the account "user-a".
        serviceBindings: { ACCOUNTS: () => new Response() },
      },
    }),
  ],
  test: { include: ["test/**/*.test.ts"], setupFiles: ["./test/setup.ts"] },
});
