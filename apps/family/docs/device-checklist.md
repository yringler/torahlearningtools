# Family app: device checklist

Things the unit and widget tests cannot prove. Run the whole list on **one iPhone or iPad and one Android phone or
tablet** before the first store submission (03-plan §6.6), and the affected items again whenever the shell, the
plugin or a platform file changes. Record the device, OS version, build number and date next to each pass.

Builds: Android `flutter run` / `flutter build apk --debug` (installs as `com.torahlearningtools.family.debug`, next
to the Play build); iOS from Xcode on a Mac, or the TestFlight build from the `ios` job. For the inspection items
use a **debug** build: Chrome → `chrome://inspect` for Android, Safari → Develop → [device] for iOS (debugging is on
only in debug builds).

| Device | OS | Build | Date | Tester |
| --- | --- | --- | --- | --- |
| | | | | |
| | | | | |

## 1. Bridge and contract

- [ ] **Document-start injection runs before page scripts.** In a debug build, open By Heart and Flashcards; in the
      remote inspector, `window.TLTFamily` exists and the tool's first log or `ready` message arrives with the right
      settings (e.g. a Flashcards "lists open up to 2" lock shows on first paint, not after a flash of unlocked
      lists).
- [ ] The global is not injected into subframes, and a page on another origin (e.g. type an external URL in the
      inspector's console: `location.href = "https://example.com"`) gets no `TLTFamily` and is refused by the shell.
- [ ] `ready` from each Tier-1 tool appears in the parent area (per-tool settings show their controls, not "Not
      supported yet").
- [ ] Changing a tool's setting in the parent area, then reopening the tool, applies the new value (the WebView was
      recreated).

## 2. Offline and storage

- [ ] **iOS service workers with App-Bound Domains.** Open By Heart and Flashcards once online. Airplane mode, kill
      the app, reopen: both open and work offline. In Safari's inspector, Application → Service Workers shows them
      registered.
- [ ] Android: the same offline test.
- [ ] A story tool offline shows "Needs internet" with Try again and Home; Try again works once back online.
- [ ] A tool never opened before, offline: "Needs internet", not a blank page.
- [ ] More than 3 service workers on iOS (WebKit bug 227531): open every enabled tool in turn, then go back to By
      Heart and Flashcards offline. Both still work.
- [ ] **ITP storage survival (iOS).** Flashcards progress (localStorage) is still there after a week in which the
      app was used daily but Flashcards was not opened. (Long-running; start it early and note the dates.)

## 3. Media and screen

- [ ] **Audio autoplay between tracks.** Bedtime Stories plays the next track with no tap, on both platforms.
- [ ] **Keep-awake.** While audio plays, the screen does not sleep; after it stops, the normal timeout returns.
- [ ] Going to Home or the background pauses a page's own playback and stops the clock.
- [ ] **Lifecycle on screen lock.** Lock the screen inside a tool for 2 minutes: the time used does not grow while
      locked, and a page's own playback pauses. Native audio (Kids' Stories, Bedtime Stories, Story Library, the
      shiurim tools) keeps playing only with the parent's "Keep listening" switch on, and then its time keeps counting.

## 4. Navigation and links

- [ ] **Back gesture.** Android system back (predictive back on Android 14+) goes back inside the tool first, then
      to Home; it never closes the app from inside a tool. iOS: swipe back works inside the tool; Home is the bar's
      button.
- [ ] A link to another enabled tool switches tools; a link to a disabled tool shows "Ask a parent".
- [ ] **`url_launcher`.** An outbound link (e.g. a `mailto:` or an external site in a tool) asks for the PIN, then
      opens in the browser or mail app. Cancel on the PIN pad leaves the child in the tool.
- [ ] `https://torahlearningtools.com/privacy` and `/delete-account` open inside the app without the PIN.

## 5. No third-party requests

- [ ] **No Turnstile in the app.** Debug build, remote inspector's Network panel open, preserve log on. In By Heart,
      start sign-in (learner and parent forms): the PIN is asked first ("Ask a grown-up to sign in"), and after the
      PIN the form appears and the email code arrives. The Network panel shows **no request to
      `challenges.cloudflare.com`**, or to any host other than the tool's own and our subdomains.
- [ ] The same Network check for each tool's home page and the story audio: every request goes to
      `*.torahlearningtools.com` (note the audio host for the Kids review; 02 §5.2).
- [ ] By Heart inside the app shows no pricing note and no Google Play badge.

## 6. Parent PIN and recovery (04-parent-auth.md)

- [ ] **Reinstall on iOS really clears the PIN.** Set a PIN, delete the app, install again: setup starts from the
      adult check, and the old PIN does not work anywhere. (The Keychain survives uninstall; the app's fresh-install
      wipe must remove it.)
- [ ] **Android restore and device transfer do not bring the PIN back.** Set a PIN; run
      `adb shell bmgr backupnow com.torahlearningtools.family` (it should back up nothing), uninstall, reinstall:
      setup starts fresh. If a second device is available, a device-to-device transfer (Android 12+) also arrives
      without the PIN, settings or link.
- [ ] **Clock set back during a wrong-PIN wait stays locked.** Enter 5 wrong PINs (30 s wait), set the device clock
      back an hour, return to the app: the pad still refuses until the wait has really passed (uptime), and never
      unlocks early.
- [ ] Wrong-PIN schedule on a device: no wait for tries 1–4, then 30 s; a right PIN resets it.
- [ ] **Recovery with the app killed between confirm and the new PIN.** Email linked, reset-by-email on: Forgot PIN
      → code email arrives → type the code → when asked for the new PIN, kill the app from the app switcher → reopen
      within 15 minutes: it resumes at "choose a new PIN". After 15 minutes it asks to start again.
- [ ] The "PIN reset by email" entry is on the parent area's front page, and the notice email arrived.
- [ ] Changing the PIN with an email linked, in airplane mode: refused with "Connect to the internet…"; the old PIN
      still works. Online: the "PIN changed" email arrives.
- [ ] 10 wrong PINs in a row with an email linked: the "someone is guessing" email arrives (at most once a day).
- [ ] Remove the email offline: it disappears locally; after going online and relaunching, the "This email was
      removed" email arrives.
- [ ] The parent area re-locks on leaving it, on going to the background, and after 5 minutes idle.

## 7. Time limits

- [ ] A tool with a 3-minute limit shows the 2-minute warning, then the time's-up overlay; "Parent: add 15
      minutes" asks for the PIN and adds the time for today only.
- [ ] The day rolls over at 04:00 local time (set the clock forward past 04:00 the next day: usage resets; then
      back: it does not reset again).
- [ ] Usage in the parent area matches the minutes actually spent (within a minute) after a mix of tools, Home and
      backgrounding.

## 8. Install and store build

- [ ] The Play internal-track build installs on a supervised child's device through Family Link, and Family Link
      shows "Torah Learning Tools" as its own app.
- [ ] The TestFlight build installs and runs; the app name under the icon is "Torah Learning Tools".
- [ ] Landscape on iPad and Android tablets; iPhone stays portrait.
