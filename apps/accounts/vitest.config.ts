import { cloudflareTest, readD1Migrations } from "@cloudflare/vitest-plugin";
import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

const root = fileURLToPath(new URL(".", import.meta.url));

export default defineConfig({
  plugins: [
    cloudflareTest({
      wrangler: { configPath: `${root}wrangler.jsonc` },
      miniflare: {
        bindings: {
          TEST_MIGRATIONS: await readD1Migrations(`${root}migrations`),
          BASE_URL: "https://accounts.example.com",
          COOKIE_DOMAIN: "example.com",
          COOKIE_PREFIX: "tlt",
          PASSKEY_DOMAIN: "example.com",
          APP_ORIGINS: "https://app.example.com,https://*.preview.example",
          AUTH_SECRET: "test-secret-0123456789abcdef0123456789abcdef",
          RESEND_API_KEY: "test",
          REVIEW_EMAIL: "review@example.com",
          REVIEW_CODE: "246810",
          // Few enough to use up within a test's five seconds on a slow machine.
          MAX_EMAILS_PER_DAY: "60",
        },
      },
    }),
  ],
  test: { include: ["test/**/*.test.ts"], setupFiles: ["./test/setup.ts"] },
});
