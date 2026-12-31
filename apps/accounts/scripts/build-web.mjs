import { cpSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { build } from "esbuild";
import { checkHome, writeAppLinks } from "./app-links.mjs";

rmSync("dist", { recursive: true, force: true });
mkdirSync("dist");
for (const file of ["index.html", "style.css", "_headers"]) cpSync(`web/${file}`, `dist/${file}`);
await build({ entryPoints: ["web/main.ts"], outfile: "dist/main.js", bundle: true, minify: true, format: "esm", target: "es2022" });
writeAppLinks("dist");
checkHome();
// Staging's passkeys are for its own host, not to be offered among people's real ones. By this file that host lets a page on
// another one use them. The real ones are for the domain of both the site and the web app, which needs no such leave.
writeFileSync("dist/.well-known/webauthn", JSON.stringify({ origins: ["https://app-staging.shiurim.torahlearningtools.com"] }));
