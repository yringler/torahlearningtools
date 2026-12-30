import { cpSync, mkdirSync, rmSync } from "node:fs";
import { build } from "esbuild";

rmSync("dist", { recursive: true, force: true });
mkdirSync("dist");
for (const file of ["index.html", "style.css", "_headers"]) cpSync(`web/${file}`, `dist/${file}`);
await build({ entryPoints: ["web/main.ts"], outfile: "dist/main.js", bundle: true, minify: true, format: "esm", target: "es2022" });
