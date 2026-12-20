// Reads Cloudflare Web Analytics (RUM) through the GraphQL Analytics API.
//
// Every site in the account's Web Analytics reports page loads into one account-level dataset,
// `rumPageloadEventsAdaptiveGroups`. Each row there is a group of page loads that share the
// dimensions you ask for; `count` is page views and `sum.visits` is visits (a page view whose
// referrer is not the same host, i.e. someone arriving). Grouping by `requestHost` is what splits
// the data per site, so the dashboard needs no list of sites: whatever hostnames report show up.
// "Adaptive" means Cloudflare may sample busy periods; counts are then scaled-up estimates.
// Docs: https://developers.cloudflare.com/analytics/graphql-api/

export const GRAPHQL_URL = "https://api.cloudflare.com/client/v4/graphql";

export interface Creds {
  accountId: string;
  apiToken: string;
}

export interface Range {
  start: string; // YYYY-MM-DD, inclusive
  end: string; // YYYY-MM-DD, inclusive
}

export interface Row {
  key: string;
  views: number;
  visits: number;
}

export interface DailyRow {
  date: string;
  views: number;
  visits: number;
}

export interface Overview {
  hosts: Row[];
  daily: DailyRow[];
}

export interface HostReport {
  host: string;
  daily: DailyRow[];
  paths: Row[];
  referrers: Row[];
  countries: Row[];
  devices: Row[];
}

interface Group {
  count: number;
  sum: { visits: number };
  dimensions: Record<string, string>;
}

type Accounts = Record<string, Group[]>;

interface GraphQlResponse {
  data: { viewer: { accounts: Accounts[] } } | null;
  errors: { message: string }[] | null;
}

export class AnalyticsError extends Error {}

export async function query(
  creds: Creds,
  gql: string,
  variables: Record<string, unknown>,
  fetcher: typeof fetch = fetch,
): Promise<Accounts> {
  const res = await fetcher(GRAPHQL_URL, {
    method: "POST",
    headers: { Authorization: `Bearer ${creds.apiToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ query: gql, variables: { accountTag: creds.accountId, ...variables } }),
  });
  if (!res.ok) throw new AnalyticsError(`GraphQL HTTP ${res.status}: ${(await res.text()).slice(0, 300)}`);
  const body = (await res.json()) as GraphQlResponse;
  if (body.errors && body.errors.length > 0) {
    throw new AnalyticsError(body.errors.map((e) => e.message).join("; "));
  }
  const account = body.data?.viewer.accounts[0];
  if (!account) throw new AnalyticsError("No account in response: check CF_ACCOUNT_ID and the token's account scope");
  return account;
}

function toRows(groups: Group[] | undefined, dim: string, fallback = "(none)"): Row[] {
  return (groups ?? []).map((g) => ({
    key: g.dimensions[dim] || fallback,
    views: g.count,
    visits: g.sum.visits,
  }));
}

function toDaily(groups: Group[] | undefined): DailyRow[] {
  return (groups ?? []).map((g) => ({ date: g.dimensions["date"] ?? "", views: g.count, visits: g.sum.visits }));
}

/** Fills days with no traffic so the chart's x-axis is continuous. */
export function fillDays(rows: DailyRow[], range: Range): DailyRow[] {
  const byDate = new Map<string, DailyRow>();
  for (const r of rows) {
    const prev = byDate.get(r.date);
    byDate.set(r.date, prev ? { date: r.date, views: prev.views + r.views, visits: prev.visits + r.visits } : r);
  }
  const out: DailyRow[] = [];
  const d = new Date(`${range.start}T00:00:00Z`);
  const end = new Date(`${range.end}T00:00:00Z`);
  while (d <= end) {
    const date = d.toISOString().slice(0, 10);
    out.push(byDate.get(date) ?? { date, views: 0, visits: 0 });
    d.setUTCDate(d.getUTCDate() + 1);
  }
  return out;
}

const FIELDS = "count sum { visits }";

const OVERVIEW_QUERY = `
query Overview($accountTag: string!, $start: Date!, $end: Date!) {
  viewer { accounts(filter: { accountTag: $accountTag }) {
    hosts: rumPageloadEventsAdaptiveGroups(limit: 200, orderBy: [count_DESC],
      filter: { date_geq: $start, date_leq: $end }) { ${FIELDS} dimensions { requestHost } }
    daily: rumPageloadEventsAdaptiveGroups(limit: 400, orderBy: [date_ASC],
      filter: { date_geq: $start, date_leq: $end }) { ${FIELDS} dimensions { date } }
  } }
}`;

const HOST_QUERY = `
query Host($accountTag: string!, $start: Date!, $end: Date!, $host: string!) {
  viewer { accounts(filter: { accountTag: $accountTag }) {
    daily: rumPageloadEventsAdaptiveGroups(limit: 400, orderBy: [date_ASC],
      filter: { date_geq: $start, date_leq: $end, requestHost: $host }) { ${FIELDS} dimensions { date } }
    paths: rumPageloadEventsAdaptiveGroups(limit: 25, orderBy: [count_DESC],
      filter: { date_geq: $start, date_leq: $end, requestHost: $host }) { ${FIELDS} dimensions { requestPath } }
    referrers: rumPageloadEventsAdaptiveGroups(limit: 15, orderBy: [count_DESC],
      filter: { date_geq: $start, date_leq: $end, requestHost: $host }) { ${FIELDS} dimensions { refererHost } }
    countries: rumPageloadEventsAdaptiveGroups(limit: 15, orderBy: [count_DESC],
      filter: { date_geq: $start, date_leq: $end, requestHost: $host }) { ${FIELDS} dimensions { countryName } }
    devices: rumPageloadEventsAdaptiveGroups(limit: 5, orderBy: [count_DESC],
      filter: { date_geq: $start, date_leq: $end, requestHost: $host }) { ${FIELDS} dimensions { deviceType } }
  } }
}`;

export async function getOverview(creds: Creds, range: Range, fetcher: typeof fetch = fetch): Promise<Overview> {
  const a = await query(creds, OVERVIEW_QUERY, { ...range }, fetcher);
  return { hosts: toRows(a["hosts"], "requestHost"), daily: fillDays(toDaily(a["daily"]), range) };
}

export async function getHost(
  creds: Creds,
  range: Range,
  host: string,
  fetcher: typeof fetch = fetch,
): Promise<HostReport> {
  const a = await query(creds, HOST_QUERY, { ...range, host }, fetcher);
  return {
    host,
    daily: fillDays(toDaily(a["daily"]), range),
    paths: toRows(a["paths"], "requestPath"),
    referrers: toRows(a["referrers"], "refererHost", "(direct)"),
    countries: toRows(a["countries"], "countryName", "(unknown)"),
    devices: toRows(a["devices"], "deviceType", "(unknown)"),
  };
}
