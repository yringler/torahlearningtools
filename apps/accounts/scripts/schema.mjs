// Prints the tables that better-auth needs for src/options.ts. After changing that, or upgrading
// better-auth, put what differs from migrations/ in a NEW migration.  npm run schema
import { DatabaseSync } from "node:sqlite";
import { build } from "esbuild";
import { getMigrations } from "better-auth/db/migration";

const out = await build({ entryPoints: ["src/options.ts"], bundle: true, write: false, format: "esm", platform: "node", packages: "external" });
const { writeFileSync, rmSync } = await import("node:fs");
const file = new URL("../.schema-options.mjs", import.meta.url);
writeFileSync(file, out.outputFiles[0].text);
try {
  const { plugins, session } = await import(file.href);
  const { compileMigrations } = await getMigrations({
    database: new DatabaseSync(":memory:"),
    session,
    plugins: plugins({ sendCode: async () => {}, passkey: {} }),
  });
  process.stdout.write((await compileMigrations()).replace(/;\s*/g, ";\n"));
} finally {
  rmSync(file);
}
