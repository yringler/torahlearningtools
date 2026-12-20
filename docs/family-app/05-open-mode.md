# Family app: open mode and the parental-controls switch

Status: design proposal for the owner and the implementation team. Builds on `01-concept.md` (product), `02-technical.md`
(shell, time engine), `03-plan.md` (work packages, ownership map) and `04-parent-auth.md` (PIN and email). Where this doc
changes one of those, §9 lists the change. Code references are to `apps/family/lib` as of `main`.

Owner decisions already taken (not re-opened here):

- The default is **open**: "here you are, do whatever you want". No PIN, no time limits, no hidden tools.
- The app stays **positioned as a kids' app** (iOS Kids category, ages 6–8; Play Families). All content, including the
  shiurim, is Torah content the owner is comfortable with. Parental controls sit on top, always available. Do **not**
  switch to "mixed audience".
- The rules Kids and Families strictly require still apply in open mode: nothing takes a child outside the app, and no
  purchases. Links out are never opened, in either mode: a link is shown to copy, so **no gate is needed** for it
  (§2.4, §5, `06-allowlist.md`).

---

## 0. Decisions in one table

| Question | Decision |
|---|---|
| Modes | Three states, stored as `FamilySettings.mode`: `unchosen` (fresh install, before the first-launch choice), `open` (default after choice), `child` (parental controls on). |
| First launch | One screen: "Set up with parental controls?" with **Not now** (= open) and **Set up parental controls** (= child setup). Nothing is forced. |
| If dismissed | "Not now" sets mode `open`. A dismissible card on Home ("Using this with children?") is shown in open mode until closed once. It never comes back after that. |
| Always findable | The **Parents** button stays in the Home header in both modes. In open mode it opens the **Parents** page (set-up entry, About). In child mode it opens the parent area (which has the same entry: "Turn off parental controls"). |
| Open mode: tools | **All catalog tools are on**, including Story Library and the three shiurim tools. No hiding in open mode. A parent who wants fewer tools uses child mode. |
| Open mode: limits and counting | No limits, no time's-up screen, no tile labels, **no time counting at all** (nothing written to `family.v1.usage`). The parent summary is a child-mode feature. |
| Open mode: links out | **Never opened.** A link to another site or an email address shows a sheet with the address to copy (`06-allowlist.md` §3.2). No gate, in either mode. |
| Open mode: Parents page | Behind the same adult check. Shows "Parental controls: off", the set-up entry, and About. |
| Switching to child | Reuse the existing setup flow (adult check → PIN → optional email → tools → done). If a PIN is already stored, the flow asks for it instead of choosing one. |
| Switching to open | From the child parent area, behind the PIN, with a confirm screen that explains what happens. **Keeps** the PIN, the linked email, and the per-tool settings (dormant). Logged. |
| Existing installs | `setupDone && PIN set` and no `mode` field → `child`. Nothing changes for them. |
| Kids/Families | Positioning unchanged. Links out are never opened, in both modes, so no gate is needed. No purchases. Store answers need the edits in §8. |

---

## 1. First launch

### 1.1 Flow

```
Launch (mode unchosen, no PIN)
  └─ Screen A: "Set this up with parental controls?"
       ├─ [Not now]                      → mode = open → Home (open)   (Dismissed: no nag, card on Home)
       └─ [Set up parental controls]     → Adult check → New PIN ×2 → (Email, optional) → Tools → [Turn on] → Home (child)
```

Screen A is shown once, when the mode is `unchosen`. A device killed in the middle of child setup (PIN saved,
`setupDone` false) resumes the child setup (§7).

### 1.2 Screen A (wireframe)

```
+--------------------------------------------------+
|                                                  |
|   Torah Learning Tools                           |
|                                                  |
|   Set this up with parental controls?            |
|                                                  |
|   Parental controls let you choose which tools   |
|   a child can use, and set daily time limits.    |
|   Skip it and everything stays open.             |
|                                                  |
|   [      Set up parental controls      ]         |   (secondary: outlined)
|   [              Not now              ]          |   (primary: filled, default focus)
|                                                  |
|   You can set this up any time under Parents.    |
+--------------------------------------------------+
```

Copy:

- Title: **Set this up with parental controls?**
- Body: **Parental controls let you choose which tools a child can use, and set daily time limits. Skip it and everything
  stays open.**
- Primary: **Not now**. Secondary: **Set up parental controls**.
- Footer: **You can set this up any time under Parents.**

Why "Not now" and not "Skip": it is a real, equal choice for an adult who does not have children on the device. "Not
now" reads as temporary, which is the truth; the card on Home and the Parents button bring it back.

Order of the two buttons: primary is "Not now" because the default experience is open. Both are full-width, 48 dp minimum
height.

### 1.3 Dismissal and the Home card

Open mode, Home, a dismissible card above the tiles (shown until its X is tapped once):

```
+--------------------------------------------------+
|  Using this with children?                  [x]  |
|  Set up parental controls to choose their tools  |
|  and set time limits.                            |
|  [ Set up parental controls ]                    |
+--------------------------------------------------+
```

- The X stores `setupPromptDismissed: true` (new field, §6). The card never returns on its own.
- The card is not shown in child mode (it would be noise there).
- Accessibility: the X has the label "Hide this suggestion"; the card is a single focus group with the button last.

After the card is dismissed, the only way back is the **Parents** button. That is deliberate: the owner asked for
"prominent once, then findable".

---

## 2. Open mode: Home and the rest

### 2.1 Home (wireframe)

```
+--------------------------------------------------+
|  Torah Learning Tools                [Parents]   |
|  ------------------------------------------------ |
|  [ Using this with children? ... ]          [x]  |   (only until dismissed)
|                                                  |
|  +-------------------+  +-------------------+    |
|  | בַּעַל פֶּה        |  | חֵדֶר              |    |
|  | By Heart          |  | Cheder Flashcards |    |
|  | Learn mishnayos…  |  | Hebrew words…     |    |
|  +-------------------+  +-------------------+    |
|  | לַיְלָה טוֹב       |  | סִפּוּרִים          |    |
|  | Bedtime Stories   |  | Kids' Stories     |    |
|  +-------------------+  +-------------------+    |
|  … Story Library, Chassidus Shiurim Archive,     |
|    Explore the Shiurim, Shiurim Collections       |
+--------------------------------------------------+
```

- All eight catalog tools, in catalog order. No time labels. No "No tools are switched on" empty state (cannot happen in
  open mode).
- The **Parents** button is the same text as in child mode. Its label is unchanged so a parent who knows it finds it.
- Tapping a tile opens the tool directly (no gate), as today.
- With open mode there is no "exactly one tool opens straight in" rule: that rule exists only to keep a child in a
  tool. Open mode keeps Home. (Cold-start auto-open stays as is in child mode.)

### 2.2 Tool screen in open mode

- The top bar shows **Home** only. No time, no "2 more minutes" notice, no time's-up overlay, no "Parent: add 15
  minutes".
- System back: back inside the tool, then Home (unchanged).
- Links to another catalog tool switch tools directly (every tool is enabled, so `decide()` returns `NavSwitchTo`).
- Links out (any other site, `mailto:`, `tel:`): the copy sheet, never opened, with no gate (`06-allowlist.md`).
- Story tools that need the network: the "Needs internet" screen is unchanged. It is not a parental block.

### 2.3 Parents page in open mode (wireframe)

Opened by the Parents button, behind the adult check (§2.4):

```
+--------------------------------------------------+
|  Parents                                  [Back]  |
|  ------------------------------------------------ |
|  Parental controls                                |
|  Off. Everything is open.                         |
|  Choose which tools a child can use, set daily    |
|  time limits, and keep the device on child mode.  |
|  [          Set up parental controls          ]    |
|  ------------------------------------------------ |
|  About this app                              >    |
+--------------------------------------------------+
```

- Copy: **Parental controls: off.** Body: **Choose which tools a child can use and set daily time limits.** Button:
  **Set up parental controls**. Row: **About this app**.
- No change log, no Today summary, no PIN change (there is no PIN screen in open mode; a stored PIN stays dormant).
- If the device was switched off from child mode before, this page shows the same card; it does not mention the
  stored PIN.

### 2.4 The adult check (the open-mode Parents button and set-up)

Today the adult check is only in setup (`setup_flow.dart`, `_Step.adult`): a multiplication question (6–12 × 6–12).
It is a reusable widget (`AdultCheckGate`, §6) with one job in open mode:

1. **Gate for entering the open-mode Parents page and child setup.** Same widget, same copy as today's setup step. A
   wrong answer asks a new question (as now).
   - Title: the reason the shell gives, for example **Parents only: answer this to continue.**
   - Body: **Answer this to continue. A grown-up can do this.**
   - Question: **What is 7 × 8?** Answer field, Continue, Cancel.
   - Cancel: **Stay in the app**.

Links out no longer use a gate. In the first version of this design the adult check guarded them. It was dropped when
the owner decided that the app never opens a link outside itself (`06-allowlist.md` §3.2): there is nothing to guard,
so the Kids category rule on links out is met by the app's behaviour, not by a question. In child mode the PIN is used
for the parent area and the time bonus, never for links.

Honest limit: a child who can multiply can pass the adult check and reach the Parents page or start child setup. That is
the same limit as today's setup, and the owner has accepted it. Child setup can't lock a child out (the PIN is chosen by
whoever runs setup; there is no lockout risk for the child).

### 2.5 Does the time engine run in open mode?

No. `TimeEngineImpl.startCounting` returns early when mode is not `child`. Reasons:

- Nothing is limited, so the count has no use.
- The parent summary (Today, week) is a child-mode feature; in open mode it is not shown.
- Less data kept on the device. The usage file is left as it was, so switching on child mode later starts a fresh count
  for the new day.

---

## 3. Switching to child mode

### 3.1 Entry points

- Screen A ("Set up parental controls").
- The Parents page in open mode (§2.3) → **Set up parental controls**.
- The Home card (§1.3) → **Set up parental controls**.

All three run the same flow.

### 3.2 Flow

Reuses `SetupFlow` (`lib/parent/setup_flow.dart`), with two changes: the adult check comes from the new shared widget, and
the final step saves mode `child`.

| Step | Screen | Notes |
|---|---|---|
| 1 | Adult check: "This short setup is for a parent. You'll choose a PIN and the tools your children can use." "What is 7 × 8?" | Same copy as today. |
| 2a | **No PIN stored:** "Choose a PIN" → "Repeat it" (weak PINs refused). | As today. |
| 2b | **PIN stored** (the device was in child mode before, then switched to open): "Enter your parent PIN" with reason "Your PIN is still saved on this device." | Same as today's existing-PIN branch. Forgot PIN is offered. |
| 3 | "Add a parent email (recommended)" (only if no email is linked and the email feature is on and online). Skip allowed. | Skipped automatically when an email is already linked. |
| 4 | "Which tools can your children use?" Switches pre-filled from the stored tool settings. (In open mode the stored values are the ones from last time; on a fresh device they are the catalog defaults, so Story Library and shiurim are off.) | Copy below. |
| 5 | **Turn on parental controls** → mode `child`, `setupDone: true`, log `parental_on`. Home (child). | |

Step 4 copy:

- Title: **Which tools can your children use?**
- Body: **You can change this later, and set daily time limits, under Parents.**
- Button: **Turn on parental controls**.

A child-mode device whose tools and limits were set before keeps them: the setup step shows the stored choices.

Child setup, if abandoned at step 2 or 3: no mode change is saved (mode stays `open`, or `unchosen` on a fresh device). If
the PIN was already saved in step 2a and the app is killed, the next launch resumes at step 2b (§7).

### 3.3 Fresh device: what is on by default

Entering child setup on a fresh device uses the catalog defaults (`defaultEnabled`), as today: By Heart, Flashcards and
the two story tools on; Story Library and the shiurim tools off. The owner may want the shiurim off by default for
children; that is the existing catalog and is not changed here.

---

## 4. Switching back to open mode

### 4.1 Where

Parent area (child mode), bottom of the front page, below **About**:

```
  ------------------------------------------------
  Parental controls                     On
  Turn off parental controls                    >
```

The row is in the parent area only, which is already behind the PIN. The same row exists in child mode on the Parents
page as "Turn off parental controls". (The Parents page is behind the PIN in child mode.)

### 4.2 Confirm screen

Tapping the row opens a full confirm screen:

```
+--------------------------------------------------+
|  Turn off parental controls?                      |
|                                                  |
|  Everything opens for anyone on this device:     |
|  - all tools, with no time limits                |
|  - the Parents button opens About and the        |
|    set-up page, not the PIN                      |
|  - links out: shown to copy, never opened        |
|                                                  |
|  Your PIN, parent email and tool choices stay    |
|  saved here. Turn controls back on at any time.  |
|                                                  |
|  [          Turn off parental controls    ]      |
|  [                Cancel                  ]      |
+--------------------------------------------------+
```

- Title: **Turn off parental controls?**
- Body bullets as above. Last paragraph: **Your PIN, parent email and tool choices stay saved here, so you can turn
  controls back on without setting up again.**
- Buttons: **Turn off parental controls** (filled, destructive colour is not used: this is a parent choice, not an
  error), **Cancel**.

### 4.3 PIN again

After the confirm button, the PIN pad asks once more: **Enter your PIN to turn off parental controls.** Forgot PIN is
offered as usual. Reason: the parent area may have been left unlocked for up to five minutes, and this switch removes
every limit.

### 4.4 Result

- Mode `open`. Log entry `parental_off`: "Parental controls turned off". The stored PIN and email are kept (dormant).
- The shell returns to Home (open). The card (§1.3) is not shown again (`setupPromptDismissed` is unchanged).
- Dormant means: the PIN is not checked anywhere in open mode. The email keeps working for PIN notices and "Forgot PIN"
  if a parent later turns controls on, and it stays linked.

Why keep the PIN instead of wiping it: turning controls back on needs no new PIN, and the email recovery path keeps its
history. A wiped PIN would mean the parent re-chooses it and a new "PIN set" entry is logged, with no safety gain. The
cost is that the PIN still exists on the device in open mode. It is stored the same way as in child mode (secure storage,
hashed), so nothing new is exposed.

### 4.5 Changing the PIN in open mode

Not possible in open mode (no PIN screens). To change it: turn controls on (§3), enter the PIN, change it in the parent
area, turn them off again. This keeps open mode free of any PIN UI. Acceptable because a parent who wants a new PIN is
already in child setup.

---

## 5. Links out, the Kids rules, and the About screen

### 5.1 Child mode (unchanged)

Links out: never opened, so no PIN: a link shows the copy sheet (`06-allowlist.md`). The PIN stays for the parent area,
the time bonus and a tool's own "a grown-up is needed" (`ParentGate`, `PinPadGate`). `04-parent-auth.md` §5.2 applies
to those, not to links.

### 5.2 Open mode

Links out: no gate. The copy sheet (`copy_link_sheet.dart`) opens the same way in both modes. The shell still builds the
gate by mode for the Parents button and for a tool's own "a grown-up is needed": `services.gate` in child mode,
`AdultCheckGate` in open mode. The `ParentGate` interface does not change.

Also gated in open mode: the Parents button (adult check), and the open-mode Parents page. Nothing else needs a gate.
No purchases exist in v1.

### 5.3 About screen

Reached from the Parents page (both modes) under **About this app**. Replaces today's `AboutPage` copy for open mode; child
mode shows the same page with one extra paragraph.

```
+--------------------------------------------------+
|  About                                    [Back]  |
|  Torah Learning Tools 1.0.0                       |
|                                                  |
|  Learning tools for children and their families: |
|  mishnayos, Hebrew words, stories and shiurim.   |
|                                                  |
|  Parental controls                    Off  [>]   |
|                                                  |
|  Privacy policy                              >    |
|  Contact us                                  >    |
|  Open-source licences                        >    |
|                                                  |
|  Children and progress are managed in By Heart.  |
|  Its parent mode has its own sign-in.            |
+--------------------------------------------------+
```

- **Parental controls** row: "Off" or "On", opens the Parents page (open) or the parent area (child, behind the PIN).
  This is the "where is it" answer the owner asked for: it is in About too.
- **Privacy policy**: opens `https://torahlearningtools.com/privacy` in the in-app legal page (allowed by
  `isInAppPage`), not in the browser.
- **Contact us**: shows the support address in the copy sheet (`06-allowlist.md` §3.2). It is not opened as a `mailto:`
  link, so there is no gate, in either mode.
- **Open-source licences**: Flutter's `showLicensePage`.
- Child-mode addition, under the first paragraph: "Use Screen Time (iPhone and iPad) or Family Link (Android) for bedtimes
  and to stop the app being deleted: deleting and reinstalling it resets the PIN and every setting here." (Already in
  today's About; keep it in child mode only.)
- The "Parent email" paragraph of today's About moves to the parent area (child mode only).

Copy for the About intro, both modes: **Learning tools for children and their families: mishnayos, Hebrew words, stories
and shiurim.** (Owner to confirm wording.)

### 5.4 Store-facing wording

The app's store description and review notes must say both modes exist. See §8.

---

## 6. Data model and interfaces (step 0, frozen before the parallel work)

All in `lib/core/settings.dart` and `lib/core/change_log.dart`, plus the one-line additions in `lib/services.dart`
if a new service is needed (none is, in this design).

```dart
// core/settings.dart
enum FamilyMode { unchosen, open, child }

class FamilySettings {
  // ...existing fields...
  final FamilyMode mode;            // NEW. see JSON migration below.
  final bool setupPromptDismissed;  // NEW. Home card closed once.
}

// JSON: "mode": "unchosen" | "open" | "child"; "setupPromptDismissed": bool. Both optional on read.
// Migration on read (no schema bump; additive):
//   mode missing and setupDone == true   → child      (every existing install)
//   mode missing and setupDone == false  → unchosen
// withCatalogUpgrade():
//   mode == child && setupDone  → as today: new tools arrive off, listed in newToolsNotice
//   mode == open                → new tools arrive ON (open mode has no parental blocks); no notice
//   mode == unchosen            → new tools get their catalog default; no notice (step 0 decision: a fresh device's
//                                 stored choices are the catalog defaults, §3.3, and open mode ignores them anyway)
// Helper:
//   FamilySettings.effectiveEnabled(ToolId) → mode == open ? true : enabled
```

```dart
// core/change_log.dart: LogKind additions
static const parentalOn  = 'parental_on';   // "Parental controls turned on"
static const parentalOff = 'parental_off';  // "Parental controls turned off"
```

**Implemented in step 0** (`lib/core/settings.dart`, `lib/core/change_log.dart`; tests in `test/core/family_mode_test.dart`):

```dart
enum FamilyMode { unchosen, open, child }          // JSON value = enum name

class FamilySettings {
  const FamilySettings({..., this.mode = FamilyMode.unchosen, this.setupPromptDismissed = false, ...});
  final FamilyMode mode;
  final bool setupPromptDismissed;
  FamilySettings copyWith({int? catalogVersion, bool? setupDone, FamilyMode? mode,
      bool? setupPromptDismissed, ProfileSettings? profile, List<ToolId>? newToolsNotice});
  bool effectiveEnabled(ToolId id);                // mode == open || isEnabled(id)
  // fromJson: "mode" wins when it is a FamilyMode name; otherwise setupDone → child, else unchosen.
  // toJson adds "mode" and "setupPromptDismissed". enabledTools, isEnabled, tool() are unchanged.
}

abstract final class LogKind {                     // added to the existing constants
  static const parentalOn = 'parental_on';         // "Parental controls turned on"
  static const parentalOff = 'parental_off';       // "Parental controls turned off"
}
```

Notes for packages 1 and 2 (step 0 decisions where §6 was open):

- **Nothing sets `mode` for you.** `FamilySettings.copyWith(setupDone: true)` leaves the mode as it was. Setup (B, `setup_flow.dart`
  step 5) must save `mode: FamilyMode.child` with `setupDone: true`; "Not now" (A) saves `mode: FamilyMode.open`; Turn off (B)
  saves `mode: FamilyMode.open` and keeps the PIN, email and tool settings.
- **Routing (A, `shell/app.dart`).** The current gate `!setupDone || !pinSet → setup` must become mode-based: `unchosen`
  → Screen A (and a child setup resumes if a PIN is stored with `setupDone` false); `open` → Home without a PIN check; `child`
  → as today.
- **Gating (A).** Use `settings.effectiveEnabled(id)` for "is this tool allowed?". Use `settings.mode == FamilyMode.child`
  for "are limits in force?" (time engine, the parent summary, tile labels).
- **Settings log.** `PrefsSettingsStore.save` writes a generic `settings` entry from a diff. A mode change is not in that
  diff yet, so B writes `parental_on` / `parental_off` explicitly (and must avoid a second generic line for the same save).
- **Dismissal (A).** The Home card's X saves `setupPromptDismissed: true`.

Read-side rules every package follows:

- Anything that asks "is this tool allowed?" uses `effectiveEnabled` (`nav_policy.decide` gets
  `enabled = mode == open ? all : settings.enabledTools`). `settings.enabledTools` keeps its meaning for child mode.
- Anything that asks "are limits in force?" checks `mode == child`.
- The stored `enabled`, `dailyMinutes` and `prefs` are never cleared by a mode change.

New shared widget, owned by package B, used by the shell: `lib/parent/ui/adult_check.dart` exports `AdultCheckGate
implements ParentGate` (same `unlock(context, {reason})` signature, so the shell only chooses which gate object to call).

Interfaces between packages:

| From | To | Interface |
|---|---|---|
| B → A | Shell asks B for the first-launch and Parents screens | `ChooseModeScreen`-style widgets are A's; the **Parents** page `OpenParentsPage({services, onSetUp, onExit})` and `SetupFlow({services, onDone})` are B's (unchanged signature). |
| B → A | Mode changes | B saves through `services.settings.save(...)` and writes the log via `services.log`. A reacts to `services.settings.changes` (already wired in `shell/app.dart` `_onSettings`). No new stream. |
| A → B | Gate choice | A passes `AdultCheckGate` to the tool screen in open mode; B owns the class. |

---

## 7. Edge cases

- **Killed during child setup at step 2 (PIN saved, `setupDone` false):** next launch, mode `unchosen` with a PIN and
  `setupDone` false → resume child setup at step 2b. Same as today's rule.
- **Killed during open→child at step 2b:** no change saved; mode stays `open`.
- **Forgot PIN during open→child:** the normal Forgot PIN path (email code if linked and allowed; otherwise reinstall).
- **Email linked, mode open:** the email stays linked and the notices keep going. A PIN change is impossible in open mode
  (§4.5), so no notices are triggered by open mode itself.
- **Child in open mode tries the Parents button:** the adult check. Passing it opens the Parents page; that page has no
  PIN-protected data.
- **Parent turns controls off with a child's tool open:** `_onSettings` already closes the tool and goes Home.
- **New tool in an update, device in open mode:** arrives on; no notice. Device in child mode: as today.
- **Story tools offline:** unchanged.

---

## 8. Store and policy

### 8.1 Position: kids' app, open by default

The owner's decision stands: the app is listed as a kids' app (iOS Kids category, ages 6–8; Play Families). Open mode
does not change the listing category.

Points the store forms must reflect (edits to `apps/family/docs/store-answers.md`):

| Where | Change |
|---|---|
| Kids, age rating (iOS) | Keep "Made for Kids → Ages 6–8". Parental controls: **Yes** (still true). Unrestricted web access: **No** (the tools and the owner's own sites only; other links are never opened). |
| Links out (iOS 1.3 / Play Families) | Links out are never opened: a link is shown with its address to copy, with no gate, because nothing leaves the app (`store-answers.md`, `06-allowlist.md` §3.2). |
| App description | Say that the app has a default open mode for parents and a child mode with the parental controls, and that all content is Torah learning. Do not promise "children only". |
| Review notes (`apps/family/metadata/ios/review_notes.txt`) | Add: how to reach child mode (Parents → Set up parental controls), the demo PIN, and that open mode is the first-launch default ("Not now"). Name the gate in open mode. The Kids reviewer must see both modes. |
| Play Families self-declaration | Keep "designed for families / children". Answer the Families questions as for the child mode; open mode adds no ads, SDKs or data collection. |
| Data safety / privacy | No change: open mode collects nothing new (no time counting, no usage). |
| Contact details | Needed for the About row; see open question 3. |

### 8.2 Risks to say out loud

- A reviewer may read "open by default with 30,000 shiurim" as adult content in a Kids-category app. Mitigation: the review
  notes say the content is Torah learning, the shiurim are a tool the parent can turn off, and no link ever leaves the
  app (a link is shown to copy). Owner has accepted this.
- Play Families policy text and Apple's Kids guidance change; the gate requirement wording above must be re-checked
  against the current text before submission (not verified here, as this design had no access to the live policies).
- The adult check is a weaker gate than a PIN. It now guards only the open-mode Parents button and set-up. Links out no
  longer have a gate in either mode (`06-allowlist.md`), so there is no fallback to a PIN for links.

---

## 9. Changes to the other docs (for the orchestrator; not edited here)

- `01-concept.md` §2 ("Home", "Getting in and out") and §3.1 ("first launch is a short setup meant for the parent"): add
  the open default and the choice screen. §3.3 (time limits): add "open mode has none".
- `04-parent-auth.md` §5.1 (first-run setup): the first step becomes Screen A. §5.2 (links out): child mode only.
  §5.3 and §5.4 unchanged. Add §5.9 "Turn off parental controls" (this doc §4).
- `03-plan.md` §1 item 3 ("First-launch setup") and §5 (ownership map): the new files in §10 below.
- `apps/family/docs/store-answers.md`: §8.1 edits.
- `apps/family/README.md`: a short "two modes" paragraph.

---

## 10. Implementation plan: three packages, parallel after step 0

The Flutter app has enough separate files that three agents can work at once, each in its own worktree, if §6 lands
first. Ownership keeps the overlap to the frozen core files.

### Step 0 (one agent, first, small): data model

- Owns: `lib/core/settings.dart`, `lib/core/change_log.dart`, `test/core/**`.
- Adds `FamilyMode`, `mode`, `setupPromptDismissed`, `effectiveEnabled`, the migration and the `withCatalogUpgrade` rule
  (§6), and the two log kinds.
- **Coordinate with the native-audio branch**, which also edits `core/settings.dart` (AudioPrefs). Land whichever is
  second on top of the first; keep this diff to the `FamilySettings` class, not `ToolSettings`.
- Tests: JSON round trip; old JSON without `mode` and `setupDone: true` → `child`; without `setupDone` → `unchosen`;
  `withCatalogUpgrade` in each mode (new tool on in open, off with notice in child); `effectiveEnabled`.

### Package 1: shell and first launch (A's files)

- Owns: `lib/shell/app.dart`, `lib/shell/home.dart`, `lib/shell/tool_screen.dart`, `lib/shell/nav_policy.dart` (call site
  only, no logic change), `lib/shell/overlays.dart` (no time overlays in open mode), new `lib/shell/choose_mode.dart`
  (Screen A and the Home card), `test/shell/**`.
- Work: `ShellRoute` routing (§7 rules), Screen A, the Home card and its X, open-mode Home (all tiles, no labels), tool
  screen in open mode (Home-only bar, gate choice), the Parents button by mode.
- Uses from B: `SetupFlow`, `OpenParentsPage`, `AdultCheckGate`, `ParentArea` (unchanged signatures).
- Tests (widget): first launch shows Screen A; "Not now" lands on Home with all eight tools and no PIN prompt; the card
  shows once and stays closed after X and an app restart; child-mode Home unchanged (golden or existing tests); links out
  in open mode show the copy sheet with no gate; a route test for each mode and the resume-setup case.

### Package 2: parent side (B's files)

- Owns: `lib/parent/**` (setup_flow, parent_area, pin_pad_gate, new `open_parents_page.dart`, new `ui/adult_check.dart`,
  `ui/info_pages.dart` About), `lib/auth/**` (no change expected), `lib/time/time_engine_impl.dart` (open mode: no
  counting), `lib/log/**` (no change beyond the new kinds' text), `test/parent/**`, `test/time/**`.
- Work: `AdultCheckGate`; `OpenParentsPage`; SetupFlow steps 2a/2b/4/5 by mode; the confirm screen and PIN re-check for
  "Turn off parental controls" (parent area row and Parents page row); the About rewrite (§5.3); the change-log entries
  `parental_on` and `parental_off`; `startCounting` no-op in open mode.
- Tests: adult check right and wrong (wrong → new question); setup with a stored PIN asks for it; turn-off needs the
  PIN and a confirm, then writes `parental_off` and keeps PIN/email/tools; turn-on writes `parental_on` and sets
  `setupDone`; time engine writes no usage in open mode and counts in child mode (existing tests keep passing); About
  shows the right text in each mode.

### Package 3: store, docs, copy review (D's files)

- Owns: `apps/family/docs/store-answers.md`, `apps/family/docs/device-checklist.md`, `apps/family/metadata/**` (review
  notes, store description), `apps/family/README.md`, `docs/family-app/01-concept.md` and `04-parent-auth.md` edits per §9
  (only if the owner approves the doc edits).
- No code. Tests: a manual checklist added to `device-checklist.md` (the flows in §1–§4 on one iOS and one Android device);
  `tool/check_contract_copies.sh` unaffected.

Interface between 1 and 2 is only the widget signatures in §6. Package 3 can start once §8 is agreed.

Merge order: step 0, then 2, then 1, then 3 (so the shell compiles against finished parent widgets). Each package runs
`dart format --set-exit-if-changed .`, `flutter analyze` and `flutter test` in `apps/family`.

---

## 11. Accessibility (all screens above)

- **Touch targets:** 48 dp minimum for every button, switch row and card action (the X on the Home card included).
- **Text scale:** all copy wraps; no fixed heights on Screen A, the Parents page, or the confirm screen. Test at 200%
  text scale on both platforms.
- **Hebrew tile labels:** each tile's semantics label is the English name first ("By Heart, Hebrew word בַּעַל פֶּה"), so a
  screen reader user hears the name, not a string of Hebrew vowels. Tile reading order is the catalog order.
- **Contrast:** primary and secondary buttons use the theme's on-colour pairs (Material 3 defaults); no text on colour
  below 4.5:1.
- **Not colour alone:** the Parental controls row says "On" or "Off" in text next to the switch. The Home card's
  purpose is stated in words, not only by an icon.
- **Focus order:** on Screen A the primary button ("Not now") gets initial focus; for the confirm screen, Cancel is the
  initial focus (the safe choice).
- **Adult check:** the answer field has a label ("Answer"), the question is read as a heading, and a wrong answer is
  announced ("Not quite. Here is another one.") by a live region.
- **No timers:** no screen auto-advances or auto-dismisses. Important: the PIN lockout countdown (existing) is announced
  as text, not only as a number.
- **Reduce motion:** no animation is required for any of the new screens.

---

## 12. Open questions for the owner (with recommended defaults)

1. **DECIDED: all eight tools on in open mode, no hiding.** Recommended: all eight tools on, including Story Library and the shiurim tools, with no hiding
   in open mode (hiding is child mode only). Alternative: keep Story Library and the shiurim tools off in open mode and
   let adults switch them on from the Parents page.
2. **DECIDED: keep the PIN and email dormant when turning controls off.** Recommended: keep both (dormant, §4.4). Alternative: wipe the
   PIN; the parent chooses a new one next time.
3. **DECIDED: "Contact us" is admin@torahlearningtools.com.** The About row shows the address in the copy sheet, not as a
   `mailto:` link (§5.3). Recommended: a support address on `torahlearningtools.com` (for example, a mailbox you already have).
4. **DECIDED (2026-12-20, supersedes the earlier answer): links out have no gate, in either mode.** They are never
   opened; the address is shown to copy (`06-allowlist.md`). The adult check stays for the open-mode Parents button and
   set-up (§2.4). Check the copy-only behaviour against the current Apple and Play text before submission (§8.2).

5. **DECIDED: positioning stays Kids category / Families policy** (no change to the store category; §8).

Not asked, decided here: open mode does not count time (§2.5); the Home card appears once and never again on its own (§1.3);
switching off needs the PIN again (§4.3).

---

## 13. Summary of what changes for existing users

- Devices in child mode (any install with a PIN and `setupDone`) see no change on update: same Home, limits, Parents
  button and PIN screens. They also gain **Turn off parental controls** in the parent area and an About row.
- Fresh installs see Screen A once. Nothing else changes for them until they choose.
