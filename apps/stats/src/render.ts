// Server-rendered HTML. No client framework: one page, a site picker, a range picker,
// an SVG bar chart and a few tables.

import type { DailyRow, HostReport, Overview, Row } from "./analytics";

export const RANGES = [1, 7, 30] as const;
export type Days = (typeof RANGES)[number];

export function esc(s: string): string {
  return s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
}

const nf = new Intl.NumberFormat("en-US");
const fmt = (n: number): string => nf.format(Math.round(n));

function sum(rows: { views: number; visits: number }[]): { views: number; visits: number } {
  return rows.reduce((a, r) => ({ views: a.views + r.views, visits: a.visits + r.visits }), { views: 0, visits: 0 });
}

/** Rounds a max up to a 1/2/5 × 10^n step so the y-axis ticks are readable. */
export function niceMax(max: number): number {
  if (max <= 0) return 1;
  const pow = 10 ** Math.floor(Math.log10(max));
  for (const m of [1, 2, 5, 10]) if (m * pow >= max) return m * pow;
  return 10 * pow;
}

/** Daily page views as bars. One series, so no legend; each bar's tooltip carries the numbers. */
export function barChart(daily: DailyRow[]): string {
  const W = 720;
  const H = 180;
  const padL = 40;
  const padB = 22;
  const padT = 8;
  const plotW = W - padL;
  const plotH = H - padB - padT;
  const top = niceMax(Math.max(0, ...daily.map((d) => d.views)));
  const n = Math.max(daily.length, 1);
  const slot = plotW / n;
  const gap = Math.min(2, slot * 0.2); // 2px surface gap between adjacent bars
  const barW = Math.max(1, slot - gap);
  const y = (v: number): number => padT + plotH - (v / top) * plotH;

  const grid = [0, 0.5, 1]
    .map((f) => {
      const v = top * f;
      return `<line x1="${padL}" x2="${W}" y1="${y(v)}" y2="${y(v)}" class="grid"/>` +
        `<text x="${padL - 6}" y="${y(v) + 4}" text-anchor="end" class="axis">${fmt(v)}</text>`;
    })
    .join("");

  const labelEvery = Math.ceil(n / 8);
  const bars = daily
    .map((d, i) => {
      const x = padL + i * slot + gap / 2;
      const h = Math.max(0, padT + plotH - y(d.views));
      const r = Math.min(4, barW / 2, h);
      // Rounded top, square bottom anchored on the baseline.
      const yTop = padT + plotH - h;
      const path = h > 0
        ? `M${x},${padT + plotH}V${yTop + r}Q${x},${yTop} ${x + r},${yTop}H${x + barW - r}Q${x + barW},${yTop} ${x + barW},${yTop + r}V${padT + plotH}Z`
        : "";
      const label = i % labelEvery === 0
        ? `<text x="${x + barW / 2}" y="${H - 6}" text-anchor="middle" class="axis">${esc(d.date.slice(5))}</text>`
        : "";
      // The hit target is the whole column, taller than the bar.
      return `<g class="bar"><title>${esc(d.date)}: ${fmt(d.views)} views, ${fmt(d.visits)} visits</title>` +
        `<rect x="${padL + i * slot}" y="${padT}" width="${slot}" height="${plotH}" class="hit"/>` +
        (path ? `<path d="${path}" class="mark"/>` : "") + `</g>${label}`;
    })
    .join("");

  return `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Page views per day" class="chart">${grid}${bars}</svg>`;
}

function table(title: string, rows: Row[], opts: { link?: (r: Row) => string; keyHeader: string }): string {
  if (rows.length === 0) return `<section><h2>${esc(title)}</h2><p class="muted">No data.</p></section>`;
  const max = Math.max(...rows.map((r) => r.views), 1);
  const body = rows
    .map((r) => {
      const name = opts.link ? `<a href="${esc(opts.link(r))}">${esc(r.key)}</a>` : esc(r.key);
      const pct = (r.views / max) * 100;
      return `<tr><td class="k"><span class="share" style="width:${pct.toFixed(1)}%"></span><span class="name">${name}</span></td>` +
        `<td class="n">${fmt(r.views)}</td><td class="n">${fmt(r.visits)}</td></tr>`;
    })
    .join("");
  return `<section><h2>${esc(title)}</h2><table><thead><tr><th>${esc(opts.keyHeader)}</th><th class="n">Views</th><th class="n">Visits</th></tr></thead><tbody>${body}</tbody></table></section>`;
}

function tiles(items: [string, string][]): string {
  return `<div class="tiles">${items.map(([k, v]) => `<div class="tile"><div class="v">${esc(v)}</div><div class="l">${esc(k)}</div></div>`).join("")}</div>`;
}

export interface PageCtx {
  days: Days;
  host: string | null; // null = all sites
  hosts: string[]; // for the picker
  email: string | null;
}

function href(host: string | null, days: Days): string {
  const p = new URLSearchParams();
  if (host) p.set("host", host);
  if (days !== 7) p.set("days", String(days));
  const q = p.toString();
  return q ? `/?${q}` : "/";
}

function header(ctx: PageCtx): string {
  const options = [`<option value="">All sites</option>`]
    .concat(ctx.hosts.map((h) => `<option value="${esc(h)}"${h === ctx.host ? " selected" : ""}>${esc(h)}</option>`))
    .join("");
  const ranges = RANGES.map((d) => {
    const label = d === 1 ? "Today" : `${d} days`;
    return d === ctx.days ? `<strong>${label}</strong>` : `<a href="${esc(href(ctx.host, d))}">${label}</a>`;
  }).join(" · ");
  return `<header>
  <h1><a href="${esc(href(null, ctx.days))}">Stats</a>${ctx.host ? ` <span class="crumb">/ ${esc(ctx.host)}</span>` : ""}</h1>
  <form method="get" action="/" class="controls">
    <select name="host" aria-label="Site" onchange="this.form.submit()">${options}</select>
    ${ctx.days !== 7 ? `<input type="hidden" name="days" value="${ctx.days}">` : ""}
    <noscript><button>Go</button></noscript>
    <span class="ranges">${ranges}</span>
  </form>
</header>`;
}

const CSS = `
:root{--surface:#fff;--text:#191919;--muted:#666;--line:#e6e6e6;--series:#257de0;--share:#cce3fd}
@media (prefers-color-scheme:dark){:root{--surface:#191919;--text:#efefef;--muted:#9c9c9c;--line:#333;--series:#338ced;--share:#183252}}
*{box-sizing:border-box}body{margin:0;font:15px/1.45 system-ui,sans-serif;background:var(--surface);color:var(--text)}
main{max-width:820px;margin:0 auto;padding:16px}a{color:inherit}h1{font-size:20px;margin:0}h1 a{text-decoration:none}
.crumb{color:var(--muted);font-weight:400}h2{font-size:15px;margin:24px 0 8px}
header{display:flex;flex-wrap:wrap;gap:12px;align-items:center;justify-content:space-between;margin-bottom:12px}
.controls{display:flex;gap:12px;align-items:center;flex-wrap:wrap}select{font:inherit;padding:4px 6px;background:var(--surface);color:var(--text);border:1px solid var(--line);border-radius:6px}
.ranges{color:var(--muted)}.ranges strong{color:var(--text)}
.tiles{display:flex;gap:12px;flex-wrap:wrap}.tile{flex:1;min-width:120px;border:1px solid var(--line);border-radius:8px;padding:10px 12px}
.tile .v{font-size:24px;font-weight:600;font-variant-numeric:tabular-nums}.tile .l{color:var(--muted);font-size:13px}
.chart{width:100%;height:auto;margin-top:12px}.chart .grid{stroke:var(--line)}.chart .axis{fill:var(--muted);font-size:11px}
.chart .mark{fill:var(--series)}.chart .hit{fill:transparent}.chart .bar:hover .hit{fill:var(--line);opacity:.5}
.grid2{display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:0 24px}
table{width:100%;border-collapse:collapse}th{text-align:left;color:var(--muted);font-weight:500;font-size:13px;border-bottom:1px solid var(--line);padding:4px 6px}
td{padding:4px 6px;border-bottom:1px solid var(--line)}.n{text-align:right;font-variant-numeric:tabular-nums;width:80px}
td.k{position:relative;word-break:break-all}.share{position:absolute;left:0;top:3px;bottom:3px;background:var(--share);border-radius:0 4px 4px 0;z-index:0}
.name{position:relative;z-index:1}.muted{color:var(--muted)}.note{color:var(--muted);font-size:13px;margin-top:24px}
.error{border:1px solid #ec4647;border-radius:8px;padding:12px;white-space:pre-wrap}
`;

function page(ctx: PageCtx, body: string): string {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>${ctx.host ? `${esc(ctx.host)} · ` : ""}Stats</title><style>${CSS}</style></head>
<body><main>${header(ctx)}${body}
<p class="note">Cloudflare Web Analytics, UTC days. Views = page loads; visits = page loads arriving from another site or typed in. Busy periods may be sampled.${ctx.email ? ` Signed in as ${esc(ctx.email)}.` : ""}</p>
</main></body></html>`;
}

export function overviewPage(ctx: PageCtx, data: Overview): string {
  const t = sum(data.hosts);
  return page(
    ctx,
    tiles([["Page views", fmt(t.views)], ["Visits", fmt(t.visits)], ["Active sites", fmt(data.hosts.filter((h) => h.views > 0).length)]]) +
      barChart(data.daily) +
      table("Sites", data.hosts, { keyHeader: "Site", link: (r) => href(r.key, ctx.days) }),
  );
}

export function hostPage(ctx: PageCtx, data: HostReport): string {
  const t = sum(data.daily);
  return page(
    ctx,
    tiles([["Page views", fmt(t.views)], ["Visits", fmt(t.visits)]]) +
      barChart(data.daily) +
      table("Pages", data.paths, { keyHeader: "Path" }) +
      `<div class="grid2">` +
      table("Referrers", data.referrers, { keyHeader: "From" }) +
      table("Countries", data.countries, { keyHeader: "Country" }) +
      table("Devices", data.devices, { keyHeader: "Device" }) +
      `</div>`,
  );
}

export function errorPage(ctx: PageCtx, message: string): string {
  return page(ctx, `<div class="error">Couldn't load analytics: ${esc(message)}</div>`);
}
