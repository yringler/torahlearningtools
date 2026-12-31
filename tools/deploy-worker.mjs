// Deploys the Worker of the current folder, making what it needs the first time: its D1 databases, and the secrets
// that are made rather than given. Run by .github/workflows/accounts.yml and shiurim-api.yml.
//
//   node ../../tools/deploy-worker.mjs [--env staging] [--generate AUTH_SECRET] [--give RESEND_API_KEY] [--maybe REVIEW_CODE] [--needs tlt-accounts]
//
// --generate  a secret made here once, if the Worker has none yet. It is never changed after: that would sign
//             everybody out.
// --give      a secret taken from the environment variable of that name; the deploy stops when it is missing and the
//             Worker doesn't have it either.
// --maybe     the same, but the deploy goes on without it.
// --needs     a Worker that a service binding points at: waits for it, since on the first push both deploy at once.
import { execFileSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";

const { values: opt } = parseArgs({
  options: { env: { type: "string" }, generate: { type: "string" }, give: { type: "string" }, maybe: { type: "string" }, needs: { type: "string" } },
});
const wrangler = (args, o = {}) => execFileSync("npx", ["wrangler", ...args], { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"], ...o });
const quiet = { stdio: ["ignore", "pipe", "pipe"] };
const envArgs = opt.env ? ["--env", opt.env] : [];

let config = readFileSync("wrangler.jsonc", "utf8");
const PLACEHOLDER = "00000000-0000-0000-0000-000000000000";
const wanted = [...config.matchAll(/"database_name": "([^"]+)", "database_id": "0{8}-0{4}-0{4}-0{4}-0{12}"/g)].map((m) => m[1]);
const mine = wanted.filter((name) => name.endsWith("-staging") === (opt.env === "staging"));
const databases = () => JSON.parse(wrangler(["d1", "list", "--json"]));
let have = databases();
for (const name of mine) {
  if (have.some((d) => d.name === name)) continue;
  console.log(`Making the database ${name}`);
  wrangler(["d1", "create", name]);
  have = databases();
}
for (const name of mine) {
  const id = have.find((d) => d.name === name)?.uuid;
  if (!id) throw new Error(`The database ${name} is not there`);
  config = config.replace(`"database_name": "${name}", "database_id": "${PLACEHOLDER}"`, `"database_name": "${name}", "database_id": "${id}"`);
}
// Beside the real one, since its paths are relative.
const file = "wrangler.deploy.jsonc";
writeFileSync(file, config);

/** The names of the Worker's secrets; null when it isn't there yet. Any other failure stops the deploy. */
function secretsOf() {
  try {
    return JSON.parse(wrangler(["secret", "list", "-c", file, "--format", "json", ...envArgs], quiet)).map((s) => s.name);
  } catch (e) {
    const said = `${e.stdout ?? ""}${e.stderr ?? ""}`;
    if (/10007|not found|does not exist/i.test(said)) return null;
    throw new Error(`Could not list the secrets: ${said}`);
  }
}

const dir = mkdtempSync(join(tmpdir(), "secrets-"));
try {
  const secrets = {};
  if (opt.generate || opt.give) {
    const there = secretsOf() ?? [];
    if (opt.generate && !there.includes(opt.generate)) secrets[opt.generate] = randomBytes(48).toString("base64url");
    if (opt.give) {
      const given = process.env[opt.give];
      if (given) secrets[opt.give] = given;
      else if (!there.includes(opt.give)) throw new Error(`The repository secret ${opt.give} is not set, and the Worker has none`);
    }
  }
  if (opt.maybe && process.env[opt.maybe]) secrets[opt.maybe] = process.env[opt.maybe];
  if (opt.needs) {
    for (let i = 0; ; i++) {
      try {
        wrangler(["deployments", "list", "--name", opt.needs, "--json"], quiet);
        break;
      } catch (e) {
        if (i === 20) throw new Error(`The Worker ${opt.needs} is not there: ${e.stderr ?? ""}`);
        console.log(`Waiting for the Worker ${opt.needs}`);
        await new Promise((r) => setTimeout(r, 30_000));
      }
    }
  }
  const secretsFile = join(dir, "secrets.json");
  writeFileSync(secretsFile, JSON.stringify(secrets), { mode: 0o600 });
  // The tables before the code that reads them: migrations only add.
  console.log(wrangler(["d1", "migrations", "apply", "DB", "--remote", "-c", file, ...envArgs], { env: { ...process.env, CI: "true" } }));
  console.log(wrangler(["deploy", "-c", file, ...envArgs, ...(Object.keys(secrets).length ? ["--secrets-file", secretsFile] : [])]));
} finally {
  rmSync(dir, { recursive: true, force: true });
  rmSync(file, { force: true });
}
