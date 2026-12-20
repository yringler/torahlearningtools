// Counterscale 3.4.1 writes to the dataset named in wrangler config, but its dashboard queries hard-code
// `FROM metricsDataset` (app/analytics/query.ts). This Worker writes to its own dataset (wrangler.jsonc), so
// after every install this rewrites those queries to read the same dataset. Runs as `postinstall`; idempotent.
// Fails if the file no longer looks as expected (check it again after upgrading Counterscale).
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const config = readFileSync(join(root, 'wrangler.jsonc'), 'utf8');
const dataset = /"dataset":\s*"(\w+)"/.exec(config)?.[1];
if (!dataset) throw new Error('patch-dataset: no "dataset" in wrangler.jsonc');

const file = join(root, 'node_modules/@counterscale/server/app/analytics/query.ts');
const src = readFileSync(file, 'utf8');
const re = /FROM (metricsDataset|\w+_stats)\b/g;
const n = src.match(re)?.length ?? 0;
if (n < 5) throw new Error(`patch-dataset: expected the dashboard's FROM clauses in ${file}, found ${n}`);
writeFileSync(file, src.replace(re, `FROM ${dataset}`));
console.log(`patch-dataset: ${n} queries now read ${dataset}`);
