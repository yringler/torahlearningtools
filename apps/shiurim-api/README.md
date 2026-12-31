# shiurim-api

What the listeners of the shiurim apps saved, for their other devices: https://api.shiurim.torahlearningtools.com. A Worker
with a D1 database. Who is asking is for [`apps/accounts`](../accounts) to say; there is no login here.

The apps are in the lessons2 repository; `packages/account` there is the other side of this.

## Sync

`POST /v1/<app>/sync` with `Authorization: Bearer <token>`; `<app>` is `archive`, `emunas` or `shaar_hayichud`, and each has
its own data.

```jsonc
{ "since": 41, "items": [{ "kind": "goal", "key": "abc", "value": "{…}", "at": 1798640000000 }] }
// →
{ "rev": 44, "items": [ /* what changed after 41, these among it */ ], "more": false }
```

- An item is one thing: a goal, a favorite, the place in one class. `value` is the app's own JSON, as text, which nothing
  here reads; `null` is a deletion, which is kept, so that a device that was away hears of it.
- **The latest `at` wins**, for the whole item. A time in the future counts as now.
- `rev` counts an account's changes in an app, in the order they came. Sending a change that lost to a later one also
  counts, so that the device gets the later one back. A device asks from the last one it had, and again
  while there is `more`.
- At most 500 items at a time, 200,000 characters each, 1.5 million characters (1.9 MB) a request, and 50,000 items an
  account and app: past that, what is there can still be changed.
- 401: signed out. 503: the accounts Worker couldn't say, which is not signed out.

Every hour it deletes what belonged to accounts that were deleted.

## Working on it

```sh
npm ci
npm test
npm run typecheck
npm run dev        # http://localhost:8791, with apps/accounts' `npm run dev` beside it
```

Deploys like `apps/accounts`: `main` to `shiurim-api`, `staging` to `shiurim-api-staging`, which asks the staging accounts and
has a database of its own.
