# Family app: product concept

Status: proposal for the owner. This is the product concept only. Mechanisms (how settings reach a web app, how
time is counted, which framework) belong to the technical design that follows.

Working name: **Torah Learning Tools** (the family app). One native app for iOS and Android that holds the kids'
tools from torahlearningtools.com and gives parents a PIN-locked place to choose which tools the child sees, for
how long, and with which options.

## 1. Who it's for, the promise, and what it is not

**For:** a parent who hands a phone or tablet to a child of about 5–12 and wants the child to use these tools and
nothing else. Typically the browser is blocked or time-limited on that device, which today also blocks the tools.

**Promise to the parent:** "Everything in here is ours and is safe to leave your child with. You decide which
tools show, how long each may be used per day, and how each one behaves. Your child cannot change any of it."

**Promise to the child:** one icon, big tiles, tap and learn or listen.

**Why it can keep that promise:** inside the app there is no URL bar, no devtools, no way to edit a query string,
cookie or localStorage. A setting the parent makes in the native parent area can be handed to a web tool and the
tool can trust it. In a browser the same setting would be a suggestion.

**It is not:**

- **A kids' browser.** The catalog is fixed by us and ships with the app. A parent cannot add a URL. A tool only
  ever shows its own site; every other link is blocked or sits behind the parent gate.
- **A parental-control suite.** It limits its own tools only. Device downtime, other apps, web filtering and
  install approval stay with Screen Time and Family Link, and the app says so in its parent area. The OS limit on
  the whole app remains the hard outer cap.
- **A new account system.** v1 has no family-app account. Settings live on the device. A parent may link an
  optional email to the device for PIN recovery and change notices. That link isn't an account: there's nothing to
  sign in to. It is served by By Heart's existing Worker, so the app still has no server of its own (see
  `04-parent-auth.md`).
- **A rewrite of the tools.** They stay web apps, deployed as today. The app is a shell around them.
- **A home for the adult products.** Shaar Hayichud has its own store apps and is not included (see §3.2).

**Honest threat model.** It stops a child who is using the app. It does not stop a child who can delete and
reinstall apps or change the device clock; the OS controls cover those, and the technical design should make the
common cases (clock set back) fail closed.

## 2. The child experience

**Home.** A launcher of large tiles, one per allowed tool, in the look of the landing page (Hebrew word, name, one
line). Each tile shows today's remaining time when the tool has a limit ("12 minutes left") and nothing when it
does not. Blocked tools are simply absent: no greyed-out tiles to nag about. A small, unlabeled-for-kids "Parents"
button sits in a corner. With exactly one allowed tool, the app opens straight into it.

**Opening a tool.** A tap opens the tool full screen. The tool keeps its own state, so the child returns to where
they left off (By Heart to the perek map, Flashcards to the week list).

**Getting in and out.** A slim native bar (or one persistent corner button; the technical phase picks) holds a
**Home** button and, when the tool is limited, the time left. Home is always one tap away and is drawn by the
shell, so it works the same in every tool, including ones that know nothing about the app. System back goes back
inside the tool first and then to Home. Leaving a tool pauses its clock.

**Time almost up.** Two minutes before the limit the bar shows a calm notice ("2 more minutes"). At the limit the
shell covers the tool with a friendly screen: "All done with Flashcards for today. See you tomorrow!", a Home
button, and a "Parent: add time" button behind the PIN (+15 minutes, today only). Audio stops. A tool that speaks
the contract (§4) is warned first so it can save; one that does not is simply covered.

**Blocked tool.** Normally unreachable because its tile is gone. If the child arrives another way (an old
notification, a link from another tool), the same kind of screen says "Ask a parent to turn this on."

**Links out of a tool.** Links to another tool in the catalog switch tools if that tool is allowed. The owner's own
sites open inside the tool. Everything else (other sites, `mailto:`) is never opened: the app shows its address in a
sheet to copy, with no PIN and no question, because the app never leaves (`06-allowlist.md`).

**No network.** Home is native and always opens. By Heart and Flashcards already work offline after their first
online use, so their tiles open normally. A tool that has never been loaded, or that needs streaming (the story
tools), shows the shell's own "needs internet" screen with Try again and Home. Timers and limits work offline.

## 3. The parent experience

### 3.1 Getting in: the parent gate

**A 4-digit PIN the parent chooses at first launch.** First launch is a short setup meant for the parent:

1. An adult-check question.
2. Choose a PIN.
3. **"Add a parent email (recommended)"**, which can be skipped. A 6-digit code is emailed and typed in here. If
   the step is skipped or fails, the parent area offers it later.
4. Pick the tools, and you're done.

After that the Parents button always asks for the PIN. The parent area locks again when the parent leaves it, when
the app goes to the background, and after 5 minutes with no input. With an email linked, changing the PIN needs a
connection: the notice email goes out first, and if it can't be sent, the PIN isn't changed.

Why a PIN and not Apple's usual "solve 14 × 3" gate: that gate keeps a small child from tapping out of the app,
but an eight-year-old passes it, and here the gate protects time limits the child wants to lift. A PIN also
satisfies the Kids category rule that links out and purchases sit behind a parental gate.

**Wrong guesses:**
- Tries 1–4 have no delay. After that the waits are 30 s, 1 min, 5 min and 15 min, then 1 hour per try.
- There is never a permanent lockout, so a child can't lock the parent out.
- After 10 wrong tries in a row, an email goes to the linked address, at most one a day.
- The parent area shows the streak.

**Forgot PIN (v1):**
- **With an email linked and "Allow PIN reset by email" on:** the PIN pad offers to email a 6-digit code. The
  parent types the code on the device and chooses a new PIN. Settings are kept, and the reset is emailed and logged.
- **Otherwise:** the only reset is reinstalling the app, which clears the settings and on-device progress. The PIN
  screen says this.
- **A parent whose child can read that inbox** turns reset-by-email off. Notices still go out.

Details are in `04-parent-auth.md`.

**Change log.** The parent area keeps an append-only log of the last 200 entries. It records:
- PIN set, changed or reset by email;
- email linked or removed;
- reset-by-email switched;
- wrong-PIN streaks;
- every settings change (tool on or off, limit changed, time added).

No screen deletes entries. A "PIN reset by email" entry stays on the parent area's front page for 30 days.

### 3.2 Tools: which ones show

A switch per tool. v1 catalog and defaults:

| Tool | Default | Notes |
|---|---|---|
| By Heart | on | |
| Cheder Flashcards | on | |
| Kids' Stories | on | |
| Bedtime Stories | on | |
| Story Library | off | Adult archive with search. A parent may turn it on for an older child. |
| Illustrated Stories of Tzaddikim | not in the catalog | Added by an app update once the publisher agrees. |
| Shaar Hayichud | not in the catalog | Adult, external, already has store apps; including it weakens the kids' positioning for both stores. |

New tools added in an app update arrive **off** on devices that are already set up, with a note in the parent
area. A parent's device never grows a new tile by itself.

### 3.3 Time limits

**v1: a daily limit per tool, plus an optional daily total for the whole app.** Each tool is "no limit" or a
number of minutes; the day resets at a fixed local time (4:00 am, so a late night doesn't count as tomorrow).
"Add 15 minutes today" is available from the time's-up screen. Time counts while the tool is on screen, and for
the story tools while audio plays.

**Not in v1: schedules ("not after 7 pm").** Downtime is exactly what Screen Time and Family Link already do for
the whole device, and a schedule here would need per-tool exceptions on day one (Bedtime Stories is for after
bedtime). Per-tool minutes are the thing the OS cannot do for us, so they come first.

**Later, and the strongest candidate:** "learning first" rules, e.g. stories open after 10 minutes of By Heart
today. No OS control can express that and it fits the product.

### 3.4 Per-tool preferences

Each tool has a short settings page in the parent area. The shell forwards the values; the tool applies them and
hides the matching controls from the child. Concrete candidates, from what the tools do today:

**By Heart** (children, progress and perek verification stay in its own parent mode; see §4.4)

- **This device is for:** one named child, or "ask who's learning". Fixing the child skips the picker so a sibling's
  progress can't be touched.
- **Guest mode: allowed / hidden.** Guest mode is ungated and never counts, so it is the obvious way round the
  perek test. Many parents will want it off on the child's device.
- **Library: shown / hidden.** The read-anything Mishnah library is fine for most, a distraction for some.
- Not duplicated here: break reminders, meaning view and text size are per child and already sync through By
  Heart's parent mode. One owner per setting.

**Cheder Flashcards** (no accounts; progress is on the device)

- **Lists open:** "up to list N". Match what the class has reached; later lists show as locked.
- **Test before moving on:** the next week opens only after the week's test reaches a chosen score (off by default;
  today everything is open).
- **Lock the list-test mix:** hide "New mix", so a child can't redeal until the easy words come up.

**Kids' Stories / Bedtime Stories** (not in this repo; proposals for when they join the contract)

- Kids' Stories: age band fixed by the parent instead of chosen by the child.
- Bedtime Stories: maximum session length (the site plays up to two hours) and no screen interaction once playing.

### 3.5 Today at a glance

The parent area opens on a small summary: minutes per tool today and this week, and (from tools that report it)
"Flashcards: List 3 ב test, 11/12" or "By Heart: ready to be tested on Berakhot 2". It is kept on the device only.

## 4. The contract between shell and web tools

Two tiers. **Tier 0** is any site in the catalog: the shell confines it to its own host, counts its time, shows or
hides it, gates its outbound links, and that is all. **Tier 1** tools implement the contract. By Heart and
Flashcards should be Tier 1 at launch; the stories sites are ours and can follow; a third-party site may stay
Tier 0 forever and still works.

### 4.1 What the shell tells a tool

- "You are inside the family app", with a contract version. The tool may then hide things that make no sense there
  (install-as-app prompts, store badges, links to the other tools).
- The parent's settings for that tool (§3.4), read-only.
- Time state: minutes left today, a two-minute warning, and "stopping now".
- Not sent: the PIN, other tools' settings, usage of other tools, any device identifier. No child profile in v1
  beyond By Heart's own "this device is for" value.

### 4.2 What a tool may tell the shell

- "Ready", with the contract version it speaks, so the shell knows whether settings were understood.
- Activity for the parent summary: lesson finished, test score, "waiting for a parent test".
- "Not a good moment" (mid-test): the shell may hold the time's-up screen for a short, fixed grace (one minute at
  most). The limit is still the shell's.
- "Parent needed": asks the shell to show the PIN before something the tool wants a grown-up for.

Everything a tool says is **advisory and display-only in v1**. Nothing a web page reports unlocks time or tools.
(The later "learning first" rule would lean on native time counting, not on a tool's claim.)

### 4.3 Enforced natively vs. left to the tool

| Shell enforces (works for every tool) | Tool honors (Tier 1 only) |
|---|---|
| Which tools are reachable | Which lists, modes or sections are open inside it |
| Daily time per tool and in total | Saving neatly when warned |
| Staying on the tool's own host | Hiding its own settings the parent has fixed |
| The gate on every link out | Reporting activity for the summary |
| The parent PIN | |

Rule of thumb: if breaking it would matter to the parent, the shell must be able to enforce it without the tool's
help. A preference a tool ignores (old cached version, Tier 0) fails soft: the parent area shows "this tool does
not support that setting yet" instead of pretending.

A tool must behave exactly as it does today when the shell is absent. Settings arrive only inside the app.

### 4.4 By Heart's own parent mode

By Heart already has a parent mode: an email sign-in as parent plus a server-checked 4-digit PIN, with a change
log and emails. The two stay **separate, with different jobs**:

- The **family-app PIN** guards the device: tools, minutes, preferences. Local, no account.
- **By Heart's parent mode** guards the learning record: children, resets, perek verification. Server-side, tied to
  the family's email, the same on every device and in the browser.

The native PIN never unlocks By Heart's parent mode and the shell never learns that PIN. Verification is server-owned
by design and a device-side secret must not become a second way in. Inside the app By Heart keeps its "Parent? Sign in
as parent" link, which is safe as it stands. The parent area links to it ("Children and progress are managed in By
Heart") so parents aren't left guessing where a setting lives. Sign-in inside the app uses the emailed **code**; the
emailed link may open in a browser the device has blocked.

The family app's optional email link (§3.1) is a **separate record** from By Heart's account, even when the parent
uses the same address. Linking an email creates no By Heart account and doesn't touch By Heart's PIN. Removing it
deletes only the family link. The rule above still holds: the native PIN never unlocks By Heart's parent mode.

## 5. Multiple children

**v1: no profiles in the shell. One set of settings per device.** Reasons:

- By Heart already has children, server-side, with its own picker. A second, unrelated list of children in the
  shell would have to be mapped to it.
- Flashcards and the story tools keep one progress per device. Real profiles mean separate web storage per child
  per tool, which is the largest single piece of technical work on the table.
- The motivating case is a device handed to one child with OS controls on it.

**Later:** profiles with their own tiles, limits and web storage, picked on Home, mapped to By Heart's children.
The v1 settings model should be written as "the default profile" so this is an addition, not a migration.

## 6. The existing Android apps

**Coexist; freeze the per-product apps; decide on retirement after the family app has run for a few months.**

- Keep By Heart and Cheder Flashcards on Play, unchanged ids, maintenance only. Families already use them, and a
  single-tool app with its own Family Link limit is still a good answer for a family that wants just that tool.
- New tools get no per-product app. They appear in the family app only.
- The landing page leads with the family app and keeps the two Play links as secondary.
- Do not auto-migrate or force a move. Flashcards progress lives in each app's own storage, so a child who moves
  starts again unless we build an export; By Heart progress follows the account. Say this plainly in the listing.
- If the family app proves itself, add a "now part of Torah Learning Tools" note to the old apps and stop
  updating them. Unpublishing is optional and can wait.

On iOS there is nothing to coexist with: the family app is the only one, because a single-site wrapper would not
pass review.

## 7. App Store angle

**Why it is an app and not a wrapped website (guideline 4.2).** The native layer does things the websites cannot:

- a native launcher and parent area that work offline;
- a parent PIN and per-tool daily time limits, enforced outside the web content;
- parent-fixed preferences that the child cannot alter, which is only possible because of the shell;
- a curated, closed catalog with gated links out;
- an on-device activity summary for the parent.

The review notes should describe it as a parental-control shell for a first-party kids' catalog and include a demo
PIN and a By Heart test account. One site in a WebView is a 4.2 rejection; this is closer to a kids' content hub.
It is still a risk and worth one early TestFlight submission before the web tools are adapted.

**Kids category: build to its rules; list in it (ages 6–8) on iOS, and under Play's Families policy.** That is
where these parents look and it is the standard reviewers will apply to an app for children anyway. It commits us to:

- **No third-party analytics, ads or scripts** in the shell or the tools as loaded in the app. A search of this repo
  found no analytics in By Heart or Flashcards. Cloudflare Turnstile on By Heart's sign-in does not load inside the
  app (`02-technical.md` §6). The stories sites are outside this repo and need the same check.
- **No link out, and no purchase.** A link out is never opened (it is shown to copy), so no parental gate is needed for
  it. The PIN (§3.1) guards the parent area and time bonuses. The shell blocks by default.
- **A privacy policy and minimal data.** The shell itself collects only one optional item: a parent email, typed
  behind the PIN, used only for that parent's own PIN recovery and notices. Removing it in the parent area deletes
  it from the server. Nothing about the child is sent. By Heart's account (a parent's email) is the other personal
  data, and it already has in-app account deletion, which Apple requires.
- **Review risk, 5.1.4(a):** kids apps "may ask for … parental contact information only for the purpose of
  complying with these statutes". A strict reviewer could read the recovery email as outside that. Mitigations: the
  email is optional, behind the gate, and explained in the review notes, and email features can be switched off per
  platform at build time. If review objects, iOS can ship without them (reinstall to reset) and Android is
  unaffected.
- **No purchases in v1.** By Heart's about text (reachable from sign-in and guest mode) mentions a possible future subscription; inside the iOS app that
  wording must go, and a real subscription would have to be an in-app purchase behind the gate.

## 8. v1, later, and open questions

**v1**

- iOS and Android app, fixed catalog: By Heart, Cheder Flashcards, Kids' Stories, Bedtime Stories, Story Library (off).
- Native home, Home button and time display over every tool, native offline and time's-up screens.
- Parent PIN; per-tool on/off; per-tool daily minutes and a daily total; "add 15 minutes".
- Optional parent email linked to the device: PIN recovery by emailed code, and change notices.
- The parent-area change log.
- Contract Tier 1 in By Heart (fixed child, guest on/off, library on/off) and Flashcards (lists open, lock mix).
- Minutes-per-tool summary on the device.
- Existing Android apps untouched.

**Later**

- "Learning first" rules; schedules if parents still ask after using OS downtime.
- Child profiles with separate storage.
- A family account (on By Heart's account record): settings and summary across devices, remote changes from the
  parent's phone.
- Stories tools on Tier 1; Flashcards "test before moving on"; richer activity in the summary.
- Illustrated Stories of Tzaddikim, when permitted.

**Open questions for the owner**

1. **Kids category on iOS: yes?** It is a one-way door in practice (stricter review of every update, the Turnstile
   question below). Recommended yes; the alternative is the Education category built to the same rules.
2. **Turnstile on By Heart sign-in inside the app** (proposed in `02-technical.md` §6, needs your sign-off): no
   Turnstile in the app. Sign-in sits behind the native PIN. The server accepts a request without a Turnstile token
   but holds it to tight rate limits, the same as `04-parent-auth.md` uses for the family routes. Do you accept
   that trade-off?
3. **The stories sites:** they are yours but not in this repo. Can they take contract work for v1, or do they ship
   as Tier 0 (on/off and time only)? Is their audio on the same host?
4. **Story Library:** in the catalog but off, as proposed, or left out with Shaar Hayichud?
5. **PIN recovery by email** (settled in `04-parent-auth.md`), with two choices left:
   - **Reset by email on or off by default** once an email is linked? Recommended: on.
   - **A recovery cool-down:** none, or a wait of N hours between asking for a code and using it? Recommended: none.
6. **Flashcards progress** for children moving from the Android app: build an export/import, or accept a fresh start?
7. **Name and listing:** "Torah Learning Tools", or a child-facing name? One new Play app id for the family app
   is assumed; the two existing ids never change.
8. **Paid plans:** does the possible By Heart subscription still stand? It decides whether in-app purchase is ever in scope.
9. **Shared tablets:** if most of your families share one tablet between several children, profiles (§5) move up.
