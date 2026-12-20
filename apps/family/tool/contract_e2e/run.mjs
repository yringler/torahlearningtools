// End-to-end check of the shell ↔ web contract without a device (docs/family-app/03-plan.md §6 step 4a).
//
// Loads the BUILT By Heart and Cheder Flashcards bundles in Chromium (the engine of Android's WebView) at their real
// https origins (served from dist/ through request interception), injects the shell's real document-start script
// (exported from Dart by test/e2e/export_scripts_test.dart), and checks that each page:
//   - posts `ready` with its contract and supported keys through the Android bridge object;
//   - reads the settings (By Heart hides guest mode and the library; Flashcards locks lists past 1);
//   - also attaches when the script runs late (the fallback path: `{type:"attached"}`);
//   - refuses an off-host iframe through the script's CSP (02 §8, the Android subframe gap).
//
// Usage: tool/contract_e2e.sh (exports the scripts, then runs this). Needs both apps built and Playwright's Chromium.
// Arguments: <scripts.json> <byheart dist> <flashcards dist>.

import { createRequire } from "node:module";
import { readFileSync, existsSync, statSync } from "node:fs";
import { dirname, extname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, "../../../..");
const require = createRequire(join(repo, "apps/cheder-flashcards/package.json"));
const { chromium } = require("@playwright/test");

const [scriptsPath, byheartDist, flashcardsDist] = process.argv.slice(2);
const scripts = JSON.parse(readFileSync(scriptsPath, "utf8"));
const dists = { byheart: resolve(byheartDist), flashcards: resolve(flashcardsDist) };

const TYPES = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".json": "application/json",
  ".svg": "image/svg+xml", ".png": "image/png", ".woff2": "font/woff2", ".woff": "font/woff", ".webmanifest": "application/manifest+json",
  ".ico": "image/x-icon", ".txt": "text/plain" };

/** Serves dist/ at the tool's origin; SPA fallback to index.html; By Heart's /api answers 401 (signed out). */
function serve(dist) {
  return async (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.startsWith("/api/")) {
      return route.fulfill({ status: 401, contentType: "application/json", body: JSON.stringify({ error: "unauthorized" }) });
    }
    let file = join(dist, decodeURIComponent(url.pathname));
    if (!file.startsWith(dist) || !existsSync(file) || statSync(file).isDirectory()) file = join(dist, "index.html");
    return route.fulfill({ status: 200, contentType: TYPES[extname(file)] ?? "application/octet-stream", body: readFileSync(file) });
  };
}

/** The Android bridge object, as the plugin's WebMessageListener would expose it (main frame only here). */
const BRIDGE = `
  window.__posted = [];
  if (window.top === window) window.tltFamilyNative = { postMessage: (s) => window.__posted.push(JSON.parse(s)) };
`;

const failures = [];
const check = (ok, what) => {
  console.log(`${ok ? "ok  " : "FAIL"} ${what}`);
  if (!ok) failures.push(what);
};

async function open(browser, tool, variant, { late = false } = {}) {
  const { origin } = scripts[tool];
  // Service workers are allowed (their script comes through the same routes), as in the app.
  const context = await browser.newContext();
  const offHost = [];
  await context.route(`${origin}/**`, serve(dists[tool]));
  await context.route("https://example.com/**", (r) => { offHost.push(r.request().url()); return r.fulfill({ body: "<p>x</p>", contentType: "text/html" }); });
  await context.route((url) => !url.href.startsWith(origin) && !url.href.startsWith("https://example.com"), (r) => r.abort());
  await context.addInitScript(BRIDGE);
  if (!late) await context.addInitScript(scripts[tool][variant]);
  const page = await context.newPage();
  const errors = [];
  page.on("pageerror", (e) => errors.push(String(e)));
  await page.goto(`${origin}/`, { waitUntil: "load" });
  if (late) await page.evaluate(scripts[tool][variant]);
  await page.waitForFunction(() => window.__posted.some((m) => m.type === "ready"), null, { timeout: 10000 }).catch(() => undefined);
  await page.waitForTimeout(500);
  return { context, page, errors, offHost };
}

const ready = (page) => page.evaluate(() => window.__posted.find((m) => m.type === "ready") ?? null);
const text = (page) => page.evaluate(() => document.body.innerText);

const browser = await chromium.launch();
try {
  // ---- By Heart ----
  for (const variant of ["defaults", "narrowed"]) {
    const { context, page, errors } = await open(browser, "byheart", variant);
    const r = await ready(page);
    check(r?.contract === 1 && ["deviceChild", "guestAllowed", "libraryShown"].every((k) => r.supports.includes(k)),
      `byheart/${variant}: ready ${JSON.stringify(r)}`);
    const t = await text(page);
    check(t.includes("Sign in as parent"), `byheart/${variant}: the sign-in choice is shown`);
    if (variant === "defaults") {
      check(t.includes("Continue as guest") && t.includes("Open the Library"), "byheart/defaults: guest and library offered");
    } else {
      check(!t.includes("Continue as guest") && !t.includes("Open the Library"), "byheart/narrowed: guest and library hidden");
    }
    check(!t.toLowerCase().includes("pricing") && !t.includes("Google Play"), `byheart/${variant}: no pricing or Play pointer in the app`);
    check(errors.length === 0, `byheart/${variant}: no page errors ${JSON.stringify(errors)}`);
    await context.close();
  }

  // ---- Flashcards ----
  for (const variant of ["defaults", "narrowed"]) {
    const { context, page, errors } = await open(browser, "flashcards", variant);
    const r = await ready(page);
    check(r?.contract === 1 && ["listsOpenUpTo", "lockMix"].every((k) => r.supports.includes(k)), `flashcards/${variant}: ready ${JSON.stringify(r)}`);
    const locked = await page.locator(".unit.locked").count();
    check(variant === "defaults" ? locked === 0 : locked > 0, `flashcards/${variant}: ${locked} locked list(s)`);
    check(errors.length === 0, `flashcards/${variant}: no page errors ${JSON.stringify(errors)}`);
    await context.close();
  }

  // ---- Late attach (no document-start support: the shell injects at onPageStarted) ----
  for (const tool of ["byheart", "flashcards"]) {
    const { context, page } = await open(browser, tool, "late", { late: true });
    check((await ready(page)) !== null, `${tool}/late: ready after {type:"attached"}`);
    if (tool === "flashcards") check((await page.locator(".unit.locked").count()) > 0, "flashcards/late: settings applied after attach");
    await context.close();
  }

  // ---- Subframe CSP ----
  for (const tool of ["byheart", "flashcards"]) {
    const { context, page, offHost } = await open(browser, tool, "narrowed");
    const result = await page.evaluate(async () => {
      const violations = [];
      document.addEventListener("securitypolicyviolation", (e) => violations.push(`${e.effectiveDirective} ${e.blockedURI}`));
      const frame = (src) => new Promise((res) => {
        const f = document.createElement("iframe");
        f.src = src;
        f.onload = () => res(true);
        document.body.append(f);
        setTimeout(() => res(false), 1500);
      });
      await frame("https://example.com/framed");
      await frame("/");
      await frame("about:blank");
      const meta = document.head.querySelector('meta[http-equiv="Content-Security-Policy"]')?.getAttribute("content") ?? null;
      return { violations, meta };
    });
    check(result.meta?.includes("frame-src 'self'; object-src 'none'") && result.meta.startsWith("default-src 'self'"),
      `${tool}: CSP meta in <head>: ${result.meta}`);
    check(offHost.length === 0, `${tool}: the off-host iframe was never requested (${offHost.length})`);
    check(result.violations.length === 1 && result.violations[0].startsWith("frame-src https://example.com"),
      `${tool}: one violation, for the off-host frame only: ${JSON.stringify(result.violations)}`);
    await context.close();
  }
} finally {
  await browser.close();
}

if (failures.length) {
  console.error(`\n${failures.length} check(s) failed.`);
  process.exit(1);
}
console.log("\nAll contract e2e checks passed.");
