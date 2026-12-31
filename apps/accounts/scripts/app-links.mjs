// The files by which a site vouches for the phone apps that may use its passkeys, made from PHONE_APPS (src/apps.ts):
// Google reads assetlinks.json, Apple the other. The real passkeys are for torahlearningtools.com, so apps/home serves them
// (npm run app-links writes them there); staging's are for its own host, so this site serves them too.
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { appLinkPath, PHONE_APPS } from "../src/apps.ts";

const HOME = fileURLToPath(new URL("../../home/public", import.meta.url));
const apps = Object.values(PHONE_APPS);
const webcredentials = { apps: apps.map(({ ios }) => ios) };
const files = {
  "assetlinks.json": apps
    .filter(({ android }) => android.sha256.length > 0)
    .map(({ android }) => ({
      relation: ["delegate_permission/common.handle_all_urls", "delegate_permission/common.get_login_creds"],
      target: { namespace: "android_app", package_name: android.package, sha256_cert_fingerprints: android.sha256 },
    })),
  "apple-app-site-association": { webcredentials },
};
/** The links in emails are to this site, so only its own file says which app opens which. (For Android the manifests do.) */
const here = {
  ...files,
  "apple-app-site-association": {
    webcredentials,
    applinks: { details: Object.entries(PHONE_APPS).map(([id, { ios }]) => ({ appIDs: [ios], components: [{ "/": appLinkPath(id) }] })) },
  },
};
const text = (json) => `${JSON.stringify(json, null, 2)}\n`;

function write(dir, all) {
  mkdirSync(`${dir}/.well-known`, { recursive: true });
  for (const [file, json] of Object.entries(all)) writeFileSync(`${dir}/.well-known/${file}`, text(json));
}
export const writeAppLinks = (dir) => write(dir, here);

export function checkHome() {
  for (const file of Object.keys(files)) {
    if (readFileSync(`${HOME}/.well-known/${file}`, "utf8") !== text(files[file])) throw new Error(`apps/home's ${file} is not of PHONE_APPS: npm run app-links`);
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) write(HOME, files);
