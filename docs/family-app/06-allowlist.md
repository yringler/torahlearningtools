# Family app: host allowlist and the copy-link sheet

Status: implemented on branch `family-allowlist` (not pushed). Inventory date: live checks of 2026-12-20. Code is in
`apps/family/lib`. This doc supersedes the earlier links-out design in `05-open-mode.md` §2.4 and §5, which said links
out sit behind a gate. They do not: nothing opens outside the app any more.

## 0. Owner decisions (binding)

1. **One allowlist**, hard-coded at build time, the only source for what the WebViews and the native player may load:
   tool pages, the owner's pages, the audio hosts and their redirect hops, and subresources.
2. **The owner's sites are fully usable inside the app.** Every `*.torahlearningtools.com` host (the apex included) and
   `shaarhayichudresources.com` load in the current tool's view. A link from one tool to another catalog tool keeps the
   tool-switch behaviour. Turnstile stays blocked.
3. **Anything else never loads, and the app never opens a browser or any other app.** A link out, and `mailto:`, shows
   a native sheet with the address and a **Copy link** button. The same in child mode and open mode: **no PIN and no
   adult check** for the sheet.
4. **iOS App-Bound Domains** collapse to the registrable domains (`torahlearningtools.com`,
   `shaarhayichudresources.com`), which cover every subdomain. To be confirmed on a device.
5. **Enforcement**: main-frame navigation by the existing delegate, subframes by the existing frame rule, and
   subresources and media by a document-start policy generated from the allowlist. Native audio checks every redirect hop.
6. **Store wording** says links out are never opened. No gate is needed, because the app never leaves.

## 1. Inventory: what the tools load

Legend: **Nav** = main-frame navigation. **Sub** = frame. **Media** = audio or video. **Res** = script, XHR, font, image.
"Native" = played by the app's native player.

### 1.1 Catalog tool pages (Nav, on the list)

| Tool | Host | Source |
|---|---|---|
| byheart | `byheart.torahlearningtools.com` | apps/baalpeh. It calls `/api/family/v1` natively (`HttpFamilyApi`), not from the page. |
| flashcards | `chederflashcards.torahlearningtools.com` | apps/cheder-flashcards |
| kidsstories | `kidsstories.torahlearningtools.com` | rabbigoldsteinstories apps/kids |
| bedtimestories | `bedtimestories.torahlearningtools.com` | rabbigoldsteinstories apps/bedtime |
| storylibrary | `storylibrary.torahlearningtools.com` | rabbigoldsteinstories apps/library (off by default) |
| shiurim | `shiurim.torahlearningtools.com` + `archive.shiurim.torahlearningtools.com` | chassidus-archive sites/apps/home and the archive |
| shiurimexplore | `explore.shiurim.torahlearningtools.com` | chassidus-archive apps/explore |
| shiurimcollections | `collections.shiurim.torahlearningtools.com` | chassidus-archive apps/mini |

### 1.2 Owner pages (Nav, now allowed in view)

`torahlearningtools.com` (landing, `/privacy`, `/delete-account`), `rabbigoldsteinstories.torahlearningtools.com`
(`/support/` with the donation links, linked from the bedtime and library tools), `kids.`, `missions.`, and
`www.shaarhayichudresources.com`.

### 1.3 Frames (Sub)

No tool has an `<iframe>`, `<embed>` or `<object>`, in source or live. `frame-src 'self'` is defensive. Turnstile
(`challenges.cloudflare.com`, byheart web sign-in) is blocked by design and is on no list.

### 1.4 Audio (Media, native and WebView)

The archive's live `recordings/audio.json` (49,039 rows) has seven `play_bases`, which the archive's own
`audio-policy.json` and CSP agree with: `chassidus.torahlearningtools.com` (14,472 rows), `media.heichalapp.com`
(27,916), `us-east-1.linodeobjects.com` (5,634), `anchor.fm` (497), `audio.zichronos.app` (418),
`otzerhachassidus.com` (1), `traffic.megaphone.fm` (1). 100 rows have no origin.

The story tools play from `storiesmedia.torahlearningtools.com` (the R2 bucket `stories`). Kids and bedtime play
natively (`nativeAudio`), and the story sources also reach it from the WebView. The story player is hls.js, which reads
playlists and segments by XHR and plays `blob:` (`packages/player`, `packages/data/src/build/hls.ts`). So the page policy
must allow it in `media-src` and `connect-src`, and `worker-src blob:` for hls.js.

**Redirects (the gap).** The old check looked only at the start URL. Live probes with `curl -L`:

| Start | Redirects to | Off the list? |
|---|---|---|
| `traffic.megaphone.fm/…mp3` | `dcs-cached.megaphone.fm` (302, then 200) | yes |
| `anchor.fm/s/…/play/…m4a` | `d3ctxlq1ktw2nl.cloudfront.net` (302, then 200; per-account name) | yes |
| `audio.zichronos.app`, `media.heichalapp.com`, `us-east-1.linodeobjects.com` | none | no |

The native player and the downloader followed these silently. They are now allowed as hops only (§3.3).

The archive's own page CSP `media-src` lists the seven origins but not the two CDN hosts. So the WebView fallback
(an archive page playing an anchor or megaphone episode in the page) can still be blocked by the archive's own policy.
That is not a change in this branch, and it needs a check on a device.

### 1.5 Other subresources (Res)

| Host | Used by | Status |
|---|---|---|
| `stats.torahlearningtools.com` | every tool's `tracker.js` (Counterscale), with XHR | Allowed (script, connect). The snippet returns early in the app, but the fallback path loads it. |
| `challenges.cloudflare.com` | byheart web sign-in only | Blocked (none in the app). |
| fonts, `fonts.googleapis.com`, `fonts.gstatic.com` | the landing page only | Not used by any tool. The archive self-hosts. |

Images: no tool loads an image from another host (stories and archive checked in source, `img-src` self and `data:`).

### 1.6 Links out (each one is now a copy sheet, unless it is an owner page)

- Shiurim `link` targets: `chassidus-content.com` (player pages), `otzerhachassidus.com/play/`, `zichronos.app`,
  `drive.google.com/file/`, `t.me/` (live only), `podcasters.spotify.com/` (live only), and `video.chasidut.net`
  (**http**, so a copy sheet, never a load).
- Stories: `www.thelivingsidrah.com/order/` (the seller), PayPal and Cash App (on the `/support/` owner page, which
  loads), `apps.apple.com` and `play.google.com` (landing), `mailto:admin@torahlearningtools.com` on every stories site,
  and `download` links to MP3s on `storiesmedia` (storylibrary `r/[id]`). A `download` link to an audio host is not an
  owner-host navigation in practice, and it is shown to copy like any other off-list link.
- Byheart: `www.sefaria.org`, `en.wikipedia.org`, `creativecommons.org`, and the Play store link, several per page
  (`target=_blank`, the same view).
- Flashcards: none.

## 2. What the app did before

- `decide()` in `nav_policy.dart`: own host → allow; another catalog host → switch or "ask a parent"; everything else
  → `NavExternal`.
- `NavExternal` → `_openExternal` → the PIN (child) or the adult check (open) → `url_launcher.launchUrl`. This was the
  only place the app opened a URL. The About "Contact us" row did the same for `mailto:`.
- Subframes: a meta CSP, `frame-src 'self'`. Subresources: no control. Native audio: a check on the start URL only.
- `WKAppBoundDomains` had all ten slots in use (the five tool hosts and the other five).

## 3. What is built

### 3.1 The one list: `lib/core/allowed_hosts.dart`

`AllowedHosts` holds everything, as build-time constants (nothing else in `lib/` names a host):

- `ownerDomains` = `{torahlearningtools.com, shaarhayichudresources.com}`. `isOwnerHost(host)` is true for either
  domain and any subdomain (case-insensitive; `torahlearningtools.com.evil.com` and `eviltorahlearningtools.com` are
  not).
- `toolHosts`: every catalog host, derived from `catalog`.
- `audioHosts`: the seven archive origins and `storiesmedia.torahlearningtools.com`, eight in all. A test pins them.
- `audioRedirectHosts`: `dcs-cached.megaphone.fm` and `d3ctxlq1ktw2nl.cloudfront.net`. Valid only as hops (§3.3).
- `subresourceHosts`: `stats.torahlearningtools.com`.
- `maxAudioRedirects` = 5.
- `isOwnerPage(url)`, `isAudioUrl(url)` (start), `isAudioHop(url)`: https, default port, no user info.
- `pageCsp()`: the policy in §3.4.

`lib/audio/audio_hosts.dart` was removed: its one list moved here.

### 3.2 Navigation: `nav_policy.dart`

`decide()` returns, in order, for a **main frame** `https`/`http` request:

1. The tool's own host, or an in-app legal page → `NavAllow`.
2. Another catalog host (https, default port, no user info) → `NavSwitchTo` if enabled, else `NavBlocked(tool)`
   ("Ask a parent to turn this on"). Over http, or on another port → it falls through to 4.
3. Any other owner host (https, default port, no user info) → `NavAllow`, in the current tool's view.
4. Anything else → `NavCopyLink(uri)`: `https` to other sites, `http`, `mailto:`, `tel:`, `intent:`, look-alike hosts,
   and Turnstile as a main-frame link.

Silent schemes (`javascript`, `data`, `blob`, `file`, `content`, `about`, …) stay silent, as before. A **subframe** is
`NavAllow` on the tool's own host only, as before. Every other subframe, owner pages included, is silent `NavBlocked`.

The `NavExternal` type is gone; `NavCopyLink` replaces it.

### 3.3 Native audio: `lib/audio/audio_redirects.dart`

`sendAudioRequest(client, url, headers)` fetches an audio URL with `followRedirects = false` and follows each hop by hand:

- the start URL must pass `AllowedHosts.isAudioUrl`, and then every `Location` (resolved against the current hop) must
  pass `isAudioHop`;
- plain `http`, user info, another port and off-list hosts are refused before they are requested;
- at most 5 redirects; a redirect with no `Location` is refused;
- the headers (a `Range`) are sent on every hop.

Callers: `JustAudioPlayer.open` resolves a stream URL first (a GET with `Range: bytes=0-0`, then the final URL goes to
just_audio; the player's own redirect following is not used); `DownloadStore._fetch` sends every download through it
and maps a refused hop to `DownloadProblem.host`.

### 3.4 The page policy (`AllowedHosts.pageCsp()`, `injected_script.dart`)

The document-start script adds a CSP meta in `<head>`, on the tool's own origins only (the origin check comes first, as
before). The policy, as built:

```
default-src 'self' blob: data:;
script-src 'self' 'unsafe-inline' blob: https://stats.torahlearningtools.com;
style-src 'self' 'unsafe-inline';
img-src 'self' data: blob:;
font-src 'self' data:;
media-src 'self' blob: <audioHosts> <audioRedirectHosts>;
connect-src 'self' blob: https://stats.torahlearningtools.com <audioHosts>;
worker-src 'self' blob:;
frame-src 'self';
object-src 'none'
```

Why each part:

- `style-src 'unsafe-inline'`: the tools' markup and the archive's inline styles. Without it, `default-src` would block
  them, which is the most likely breakage. (Not in the first sketch, which had no `style-src`.)
- `script-src 'unsafe-inline'`: the tools' own inline scripts and islands (Astro, By Heart's bundle). Not checked one by
  one. Tightening it is a later step.
- `blob:` in `script-src` and `worker-src`: hls.js creates its worker from a blob URL.
- `connect-src` with `audioHosts`: hls.js fetches playlists and segments from `storiesmedia` by XHR.
- `media-src` with `audioRedirectHosts`: the WebView fallback, when a page plays a redirected file.
- No `*`. No `unsafe-eval`.

Limits, to be checked on a device (§5):

- A meta CSP applies only to resources parsed after it. A document-start script runs before the page's `<head>`
  resources, but a resource in the initial HTML that is fetched before the meta is inserted is not covered. That is a
  gap in enforcement, not a breakage.
- A `<meta>` CSP cannot be report-only, so the policy is enforced in every build. There is no debug-only report
  mode. The check is the emulator run (§5), not a logging mode.

### 3.5 The sheet: `lib/shell/copy_link_sheet.dart`

`showCopyLinkSheet(context, uri)`: a modal sheet, the same on both platforms.

- Title: **This link opens outside the app**.
- Body: **To open it, copy the link and open it in your browser.** (For `mailto:` and `tel:`: **To use it, copy the
  address and paste it into your email or phone app yourself.**)
- The host, bold, then the copyable text in a selectable monospace box, wrapped.
- **Copy link** (**Copy address** for mail and phone) → `Clipboard.setData`, then **Copied. Paste it into your
  browser.** The sheet stays open.
- **Close**.
- `copyTextFor(uri)`: the whole URL for web links. For `mailto:` and `tel:`, the bare address or number, because a
  `mailto:` link copied whole is confusing to paste.
- No gate, in either mode. The sheet takes no mode.

Used by: `ToolScreen` for `NavCopyLink`, and About → **Contact us** (`admin@torahlearningtools.com`, no longer a
`mailto:` launch).

### 3.6 Removed

- `url_launcher`: `pubspec.yaml`, `shell_deps.dart` (`openExternal`, `launchUrl`), and the `ToolScreen` call. No
  `<queries>` entry existed for it (the only `<queries>` in the manifest is `PROCESS_TEXT`, which is unrelated).
- `ToolScreen._openExternal` and the PIN or adult gate on links out. The gate is still used for the Parents button and
  the open-mode Parents page (`AdultCheckGate`), a tool's own "a grown-up is needed" (`ParentNeeded`), and the time
  bonus.
- `subframeCsp`, replaced by `pageCsp`.

### 3.7 iOS: `ios/Runner/Info.plist`

`WKAppBoundDomains` is `torahlearningtools.com` and `shaarhayichudresources.com`: two entries, under the cap of 10.
`test/core/app_bound_domains_test.dart` checks that the entries are exactly `AllowedHosts.ownerDomains`, that every
catalog host and the sample owner pages are under one of them, and that every catalog host is an owner host.

## 4. Tests

Run in `apps/family`: `flutter analyze` and `flutter test` (all pass), `dart format --set-exit-if-changed .`,
the plugin's tests, and `tool/check_contract_copies.sh`.

- `test/core/allowed_hosts_test.dart`: the audio host snapshot (the live `play_bases` and the story host), the
  redirect hosts, `isAudioUrl` (https, default port, no user info), owner-host matching (no look-alikes), every catalog
  host is an owner host, and the page policy has no `*` and no Turnstile.
- `test/audio/audio_redirects_test.dart`: a megaphone redirect is followed by hand and the final URL returned; a
  relative `Location`; an off-list hop is refused before it is requested; an http or user-info hop is refused; more than
  5 redirects are refused; a non-audio start is never requested; the Range is sent on every hop.
- `test/shell/nav_policy_test.dart`: catalog host → switch, or ask a parent; owner pages → allowed; other sites, http,
  look-alikes, `mailto:`, `tel:`, `intent:`, and Turnstile → `NavCopyLink`; silent schemes; subframes.
- `test/shell/injected_script_test.dart`: the policy in the injected script is `AllowedHosts.pageCsp()`, its directives
  name the audio hosts and the redirect hosts, and it has no `*`.
- `test/shell/copy_link_sheet_test.dart`: the title, the host and the full URL; no "Open" control; **Copy link** writes
  the exact URL to the clipboard (mocked platform channel) and confirms it; `mailto:` shows and copies the address;
  Close; no PIN pad and no adult check, in both modes.
- `test/shell/open_mode_test.dart`, `shell_widget_test.dart`, `integration/shell_parent_test.dart`: a link out shows the
  sheet and no gate is asked, in both modes.
- `test/core/app_bound_domains_test.dart`: rewritten (see §3.7).
- `tool/contract_e2e/run.mjs` (not in CI): the meta is now the full policy, still with `frame-src 'self'; object-src
  'none'`, and the off-host frame is still the only violation.

## 5. Not verified here, and open risks

- **No emulator or device run.** The owner's emulator is in use by another agent. The policy, the sheet and the redirect
  loop are unit-tested, not run in a WebView. Check each tool on the emulator with the sheet and the audio (and in
  release, to be sure the policy does not block anything): By Heart, Flashcards, the three story tools (audio, HLS
  playback), and the three shiurim tools (native audio with downloads on, the WebView fallback).
- **Enforced, not report-only.** A wrong host in the policy shows up as a broken tool, not a log line. If a tool breaks
  under the policy, add the host to the matching list in `AllowedHosts` (the test pins the audio list; any other change
  is a visible diff).
- **`'unsafe-inline'`** in script and style is the widest part of the policy. Tightening it (hashes or nonces) needs each
  tool's inline code checked.
- **iOS App-Bound Domains.** Two entries must still register each tool's service worker and load offline. This needs
  a real device, not the simulator. Unverified.
- **Downloads.** storylibrary's `download` links point at MP3s on `storiesmedia`, which is an owner host, so the
  navigation is allowed in the view. What the WebView does with a `download` link (save the file, or navigate to the
  MP3) is not verified on either platform.
- **Owner pages inside a tool.** A non-catalog owner page loads in the current tool's WebView, with no shell policy and
  no injected script (its origin is not a tool origin). Its own subframes are not allowed unless they are the tool's own
  host. Time keeps counting for the tool the page is in.
- **The archive's own `media-src`** lacks the two CDN hosts, so its WebView fallback for anchor and megaphone episodes may
  still be blocked by the archive's policy, not ours.
- **Store policy.** Apple 1.3 and Play Families say nothing outside the app may open without a gate. The sheet opens
  nothing, which should meet it. `store-answers.md`, the listings and the review notes are updated, but the current
  policy text was not checked from here.
- **The audio snapshot** is the archive's `play_bases` as of 2026-12-20, not a live fetch. A new archive origin fails
  nothing until someone updates the set; the next probe of `audio.json` should be repeated before a release.

## 6. Files

Dart (`apps/family`): `lib/core/allowed_hosts.dart` (new), `lib/audio/audio_redirects.dart` (new),
`lib/audio/audio_hosts.dart` (removed), `lib/audio/audio_controller.dart`, `lib/audio/download_store.dart`,
`lib/audio/just_audio_player.dart`, `lib/shell/nav_policy.dart`, `lib/shell/injected_script.dart`,
`lib/shell/copy_link_sheet.dart` (new), `lib/shell/tool_screen.dart`, `lib/shell/tool_host.dart`,
`lib/shell/shell_deps.dart`, `lib/parent/ui/info_pages.dart` (About → Contact us), `pubspec.yaml` (`url_launcher` removed).

iOS: `ios/Runner/Info.plist` (`WKAppBoundDomains`).

Tests: as §4. Tooling: `tool/contract_e2e/run.mjs` (the expected meta).

Docs: this file; `02-technical.md` §0, §3.4, §3.6, §5.2, §8 gotcha 1, §7; `03-plan.md` §1 item 7, the `Info.plist` and
dependency lines, `nav_policy.dart`, `home.dart`, the test list; `05-open-mode.md` §0, §2.4, §5, §8, §12;
`04-parent-auth.md` §5.2; `01-concept.md` (links out, the gate); `apps/family/README.md`; `apps/family/docs/store-answers.md`,
`apps/family/docs/device-checklist.md`; `apps/family/metadata/android/en-US/full_description.txt`,
`apps/family/metadata/ios/en-US/description.txt`, `apps/family/metadata/ios/review_notes.txt`.

Other repos: none need a change. The archive's `audio.json` and `audio-policy.json` are read as snapshots only.
