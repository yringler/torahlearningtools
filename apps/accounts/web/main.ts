import {
  browserSupportsWebAuthn,
  browserSupportsWebAuthnAutofill,
  startAuthentication,
  startRegistration,
  WebAuthnAbortService,
  WebAuthnError,
  type PublicKeyCredentialCreationOptionsJSON,
  type PublicKeyCredentialRequestOptionsJSON,
} from "@simplewebauthn/browser";
import { APPS, appLinkPath, isPhoneApp, PHONE_APPS } from "../src/apps";
import { returnTo } from "../src/returnTo";
import { currentLang, saveLang, words } from "./words";

const lang = currentLang();
const w = words(lang);
document.documentElement.lang = lang;
document.documentElement.dir = lang === "he" ? "rtl" : "ltr";
const main = document.getElementById("main")!;
const status = document.getElementById("status")!;

type Child = Node | string | false | null | undefined;
type Props = Record<string, string | boolean | ((e: Event) => void)>;

function el<K extends keyof HTMLElementTagNameMap>(tag: K, props: Props = {}, ...children: Child[]): HTMLElementTagNameMap[K] {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(props)) {
    if (typeof value === "function") node.addEventListener(key, value);
    else if (value === true) node.setAttribute(key, "");
    else if (value !== false) node.setAttribute(key, value);
  }
  node.append(...children.filter((c): c is Node | string => c !== false && c !== null && c !== undefined));
  return node;
}

/** Shows a page. Its heading takes the focus, so that a screen reader starts there. */
function show(title: string, ...children: Child[]): void {
  WebAuthnAbortService.cancelCeremony();
  status.textContent = "";
  const heading = el("h1", { tabindex: "-1" }, title);
  main.replaceChildren(heading, ...children.filter((c): c is Node | string => Boolean(c)));
  document.title = `${title} · Torah Learning Tools`;
  heading.focus();
}

class ApiError extends Error {
  constructor(
    readonly code: string,
    readonly info: Record<string, unknown> = {},
  ) {
    super(code);
  }
}

async function api<T>(path: string, body?: unknown): Promise<T> {
  let res: Response;
  try {
    res = await fetch(path, body === undefined ? {} : { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  } catch {
    throw new ApiError("offline");
  }
  const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (!res.ok) throw new ApiError(String(json["error"] ?? json["code"] ?? "server"), json);
  return json as T;
}

function message(e: unknown): string {
  if (!(e instanceof ApiError)) return w.error;
  switch (e.code) {
    case "offline":
      return w.offline;
    case "invalid_email":
      return w.emailInvalid;
    case "email_failed":
      return w.sendFailed;
    case "rate_limited":
      return w.wait(Math.max(1, Math.ceil(Number(e.info["retryAfterSec"]) / 60)));
    case "code_wrong":
      return w.codeWrong(Number(e.info["triesLeft"]));
    case "code_locked":
      return w.codeLocked;
    case "code_expired":
      return w.codeExpired;
    default:
      return w.error;
  }
}

const ltr = (text: string): HTMLElement => el("bdi", { dir: "ltr" }, text);
const date = (iso: string): string => new Intl.DateTimeFormat(lang, { dateStyle: "medium" }).format(new Date(iso));

function go(path: string): void {
  history.pushState(null, "", path);
  void route();
}

/** A button that can't be pressed twice while it works. */
function button(text: string, cls: string, action: () => unknown): HTMLButtonElement {
  const b = el("button", { type: "button", class: cls }, text);
  b.addEventListener("click", () => {
    b.disabled = true;
    void Promise.resolve(action()).finally(() => (b.disabled = false));
  });
  return b;
}

// Signing in

/** `to`: the page that the link in the email goes on to, for it may open in another tab or browser, which knows nothing of `then`. */
function signInPage(o: { email?: string; note?: string; to?: URL | null; then: () => void }): void {
  const ask = (email: string): Promise<unknown> => api("/api/code", { email, lang, ...(o.to ? { to: o.to.href } : {}) });
  const error = el("p", { id: "email-error", class: "error", role: "alert" }, "");
  const input = el("input", {
    id: "email", type: "email", dir: "ltr", autocomplete: "username webauthn", inputmode: "email", autocapitalize: "none",
    spellcheck: "false", "aria-describedby": "email-error", value: o.email ?? "",
  });
  const submit = el("button", { type: "submit", class: "main wide" }, w.sendCode);
  const form = el(
    "form",
    {
      novalidate: true,
      submit: (e) => {
        e.preventDefault();
        void send();
      },
    },
    el("label", { for: "email" }, w.email),
    input,
    error,
    submit,
  );
  async function send(): Promise<void> {
    if (submit.disabled) return;
    submit.disabled = true;
    submit.textContent = w.sending;
    error.textContent = "";
    input.removeAttribute("aria-invalid");
    const email = input.value;
    try {
      await ask(email);
      codePage({
        title: w.checkEmail,
        email: email.trim(),
        help: w.codeHelp,
        resend: () => ask(email),
        check: (code) => api("/api/sign-in", { email, code }),
        done: o.then,
        change: () => signInPage({ ...o, email }),
        watch: true,
      });
    } catch (e) {
      error.textContent = message(e);
      submit.disabled = false;
      submit.textContent = w.sendCode;
      if (e instanceof ApiError && e.code === "invalid_email") {
        input.setAttribute("aria-invalid", "true");
        input.focus();
      }
    }
  }
  show(
    w.signIn,
    o.note ? el("p", {}, o.note) : null,
    el("p", {}, w.intro),
    form,
    browserSupportsWebAuthn() && button(w.usePasskey, "wide", () => passkeySignIn(false)),
    el("p", { class: "muted", style: "margin-top:1.5rem" }, w.sameEverywhere),
  );

  async function passkeySignIn(autofill: boolean): Promise<void> {
    try {
      const optionsJSON = await api<PublicKeyCredentialRequestOptionsJSON>("/api/auth/passkey/generate-authenticate-options");
      const response = await startAuthentication({ optionsJSON, useBrowserAutofill: autofill });
      await api("/api/auth/passkey/verify-authentication", { response });
      o.then();
    } catch (e) {
      // Closed by the person, or by the page that came after: nothing to say.
      if (autofill || (e instanceof Error && (e.name === "NotAllowedError" || e.name === "AbortError"))) return;
      error.textContent = e instanceof ApiError && e.code !== "offline" ? w.passkeyNone : message(e);
      input.focus();
    }
  }
  void browserSupportsWebAuthnAutofill().then((yes) => {
    if (yes && input.isConnected) void passkeySignIn(true);
  });
}

interface CodeStep {
  title: string;
  email: string;
  help: string;
  resend: () => Promise<unknown>;
  check: (code: string) => Promise<unknown>;
  done: () => void;
  change?: () => void;
  /** Whether the link in the email may have signed this browser in meanwhile. */
  watch?: boolean;
}

function codePage(o: CodeStep): void {
  const error = el("p", { id: "code-error", class: "error", role: "alert" }, "");
  const input = el("input", {
    id: "code", class: "code", dir: "ltr", type: "text", inputmode: "numeric", autocomplete: "one-time-code",
    "aria-describedby": "code-error code-help",
  });
  const submit = el("button", { type: "submit", class: "main wide" }, w.go);
  let busy = false;

  async function check(): Promise<void> {
    if (busy || input.value.length !== 6) return;
    busy = true;
    input.readOnly = true;
    submit.textContent = w.checking;
    error.textContent = "";
    try {
      await o.check(input.value);
      stop();
      o.done();
      return;
    } catch (e) {
      error.textContent = message(e);
      input.setAttribute("aria-invalid", "true");
      const dead = e instanceof ApiError && (e.code === "code_locked" || e.code === "code_expired");
      input.disabled = dead;
      submit.hidden = dead;
      if (dead) {
        again.textContent = w.sendNewCode;
        again.className = "main wide";
        setAgain(0);
        again.focus();
      }
    }
    busy = false;
    input.readOnly = false;
    submit.textContent = w.go;
    if (!input.disabled) {
      input.focus();
      input.select();
    }
  }
  input.addEventListener("input", () => {
    input.value = input.value.replace(/\D/g, "").slice(0, 6);
    input.removeAttribute("aria-invalid");
    void check();
  });

  const again = el("button", { type: "button", class: "plain" }, w.sendAgain);
  let timer = 0;
  function setAgain(seconds: number): void {
    clearTimeout(timer);
    again.disabled = seconds > 0;
    if (seconds > 0) timer = window.setTimeout(() => setAgain(0), seconds * 1000);
  }
  again.addEventListener("click", async () => {
    again.disabled = true;
    error.textContent = "";
    try {
      await o.resend();
      status.textContent = w.sentAgain;
      if (input.disabled) {
        status.textContent = "";
        input.value = "";
        input.disabled = false;
        submit.hidden = false;
      }
      again.textContent = w.sendAgain;
      again.className = "plain";
      setAgain(30);
      input.focus();
    } catch (e) {
      error.textContent = message(e);
      setAgain(0);
    }
  });
  setAgain(30);

  async function look(): Promise<void> {
    if (document.visibilityState !== "visible" || !o.watch || busy) return;
    const view = await api<Account>("/api/account").catch(() => null);
    if (view?.email === o.email.toLowerCase() && input.isConnected) {
      stop();
      o.done();
    }
  }
  function stop(): void {
    clearTimeout(timer);
    document.removeEventListener("visibilitychange", look);
  }
  document.addEventListener("visibilitychange", look);

  show(
    o.title,
    el("p", {}, w.codeSentTo),
    el("p", { class: "address" }, ltr(o.email)),
    o.change &&
      el("button", { type: "button", class: "plain", click: () => { stop(); o.change?.(); } }, w.changeEmail),
    el(
      "form",
      {
        novalidate: true,
        submit: (e) => {
          e.preventDefault();
          void check();
        },
      },
      el("label", { for: "code" }, w.code),
      input,
      error,
      submit,
    ),
    el("p", { id: "code-help", class: "muted", style: "margin-top:1rem" }, o.help),
    again,
  );
  input.focus();
}

/** From the link in an email. It asks first: mail scanners open links, and this may be another browser. */
async function confirmPage(): Promise<void> {
  const given = new URLSearchParams(location.hash.slice(1));
  history.replaceState(null, "", "/confirm");
  const email = given.get("e") ?? "";
  const code = given.get("c") ?? "";
  const to = returnTo(given.get("to"));
  const done = (): void => (to ? location.replace(to) : go("/account"));
  const dead = (): void => signInPage({ note: w.linkDead, email, to, then: done });
  if (!email || !/^\d{6}$/.test(code)) return dead();
  const now = await api<Account>("/api/account").catch(() => null);
  if (now?.email === email) return done();
  const error = el("p", { class: "error", role: "alert" }, "");
  show(
    w.confirmTitle,
    el("p", { class: "address" }, ltr(email)),
    now && el("p", {}, w.confirmSwitch, " ", ltr(now.email)),
    to && to.origin !== location.origin && el("p", {}, w.continueTo(to.hostname)),
    button(w.signIn, "main wide", async () => {
      try {
        await api("/api/sign-in", { email, code });
        done();
      } catch (e) {
        if (e instanceof ApiError && e.code.startsWith("code_")) dead();
        else error.textContent = message(e);
      }
    }),
    error,
  );
}

/**
 * From the link in an app's email, when it opened here and not in the app: on a computer, say, or in a mail app that
 * keeps its links to itself. Nothing is used up: it shows the code, for the app.
 */
function appPage(id: string): void {
  if (!isPhoneApp(id)) return go("/");
  const name = APPS[id];
  const given = new URLSearchParams(location.hash.slice(1));
  const code = given.get("c") ?? "";
  const link = `${location.host}${appLinkPath(id)}#${new URLSearchParams({ e: given.get("e") ?? "", c: code }).toString()}`;
  // Android opens an app that is asked for by name, even one that it doesn't give links to; without it, its Google Play page.
  const open = /Android/.test(navigator.userAgent) && `intent://${link}#Intent;scheme=https;package=${PHONE_APPS[id].android.package};end`;
  show(
    w.appTitle(name),
    ...(/^\d{6}$/.test(code)
      ? [
          open && button(w.appOpen(name), "main wide", () => void (location.href = open)),
          el("p", { style: "margin-top:1.5rem" }, open ? w.appOrCode(name) : w.appCode(name)),
          el("p", { class: "code", dir: "ltr" }, code),
        ]
      : [el("p", {}, w.appNoCode(name))]),
  );
}

// The account

interface Account {
  email: string;
  passkeys: { id: string; name: string | null; createdAt: string | null }[];
  devices: { id: string; client: string; lastUsed: string; current: boolean }[];
}

/** A question in place of `row`, answered there: no dialog of the browser's. */
function ask(row: HTMLElement, question: string, yes: string, action: () => Promise<unknown>): void {
  const was = [...row.childNodes];
  const error = el("p", { class: "error", role: "alert" }, "");
  const cancel = el("button", { type: "button" }, w.cancel);
  cancel.addEventListener("click", () => {
    row.replaceChildren(...was);
    row.querySelector("button")?.focus();
  });
  row.replaceChildren(
    el(
      "div",
      {},
      el("p", {}, question),
      cancel,
      " ",
      button(yes, "bad", () => action().catch((e: unknown) => (error.textContent = message(e)))),
      error,
    ),
  );
  cancel.focus();
}

async function accountPage(note?: string): Promise<void> {
  let view: Account;
  try {
    view = await api<Account>("/api/account");
  } catch (e) {
    if (e instanceof ApiError && e.code === "signed_out") return signInPage({ then: () => go("/account") });
    const again = button(w.go, "main wide", () => accountPage());
    return show(w.account, el("p", { class: "error", role: "alert" }, message(e)), again);
  }
  const passkeys = view.passkeys.map((p) => {
    const row = el("li", {}, el("div", {}, p.name ?? w.passkey, p.createdAt ? el("div", { class: "muted" }, w.passkeyAddedOn(date(p.createdAt))) : null));
    row.append(
      button(w.remove, "", () =>
        ask(row, w.passkeyRemoveQuestion, w.remove, () => api("/api/passkeys/remove", { id: p.id }).then(() => accountPage())),
      ),
    );
    return row;
  });
  const devices = view.devices.map((d) => {
    const row = el("li", {}, el("div", {}, ltr(d.client), el("div", { class: "muted" }, d.current ? w.thisDevice : w.lastUsed(date(d.lastUsed)))));
    if (!d.current) {
      row.append(
        button(w.signOut, "", () =>
          ask(row, w.signOutDevice, w.signOut, () => api("/api/devices/sign-out", { id: d.id }).then(() => accountPage())),
        ),
      );
    }
    return row;
  });
  const out: HTMLElement = el("div", {}, button(w.signOut, "wide", () => ask(out, w.signOutWeb, w.signOut, () => api("/api/auth/sign-out", {}).then(() => go("/sign-in")))));
  show(
    w.account,
    el("p", { class: "address" }, ltr(view.email)),
    el("p", {}, w.syncInApps),
    el("h2", {}, w.passkeys),
    el("ul", { role: "list" }, ...passkeys),
    browserSupportsWebAuthn() &&
      el("div", {}, button(w.passkeyAdd, "wide", () => passkeyPage(view.email)), el("p", { class: "muted" }, w.passkeyAddDetail)),
    el("h2", {}, w.devices),
    el("ul", { role: "list" }, ...devices),
    out,
    button(w.deleteAccount, "bad wide", () => go("/delete")),
  );
  if (note) status.textContent = note;
}

function passkeyPage(email: string): void {
  const error = el("p", { class: "error", role: "alert" }, "");
  async function add(): Promise<void> {
    try {
      const optionsJSON = await api<PublicKeyCredentialCreationOptionsJSON>("/api/auth/passkey/generate-register-options");
      const response = await startRegistration({ optionsJSON });
      await api("/api/auth/passkey/verify-registration", { response, name: deviceName() });
      await accountPage(w.passkeyAdded);
    } catch (e) {
      if (e instanceof ApiError && e.code === "SESSION_NOT_FRESH") return confirmFirst();
      if (e instanceof WebAuthnError && e.code === "ERROR_AUTHENTICATOR_PREVIOUSLY_REGISTERED") error.textContent = w.passkeyExists;
      else if (e instanceof Error && e.name === "NotAllowedError") return; // closed by the person
      else error.textContent = e instanceof ApiError && e.code === "offline" ? w.offline : w.passkeyFailed;
    }
  }
  /** It was a while since they signed in: this may be someone else, holding their device. */
  async function confirmFirst(): Promise<void> {
    const send = (): Promise<unknown> => api("/api/code", { email, lang, purpose: "confirm" });
    try {
      await send();
      codePage({
        title: w.confirmYou,
        email,
        help: w.codeHelpOnly,
        resend: send,
        check: (code) => api("/api/sign-in", { email, code }),
        done: () => passkeyPage(email),
      });
    } catch (e) {
      error.textContent = message(e);
    }
  }
  show(
    w.passkeyAdd,
    el("p", {}, w.passkeyExplain),
    el("p", {}, w.passkeyShared),
    button(w.go, "main wide", add),
    button(w.cancel, "wide", () => accountPage()),
    error,
  );
}

function deviceName(): string {
  const ua = navigator.userAgent;
  const found = (["iPhone", "iPad", "Android", "Windows", "Macintosh", "CrOS", "Linux"] as const).find((name) => ua.includes(name));
  return found === "Macintosh" ? "Mac" : found === "CrOS" ? "Chromebook" : (found ?? "Web");
}

async function deletePage(): Promise<void> {
  const view = await api<Account>("/api/account").catch((e: unknown) => (e instanceof ApiError && e.code === "signed_out" ? null : undefined));
  const error = el("p", { class: "error", role: "alert" }, view === undefined ? w.offline : "");
  const detail = el("p", {}, w.deleteDetail);
  if (!view) {
    return show(
      w.deleteAccount,
      detail,
      view === null && el("p", {}, w.deleteSignIn),
      view === null && button(w.signIn, "main wide", () => signInPage({ to: returnTo(`${location.origin}/delete`), then: () => void deletePage() })),
      error,
    );
  }
  const send = (): Promise<unknown> => api("/api/delete/code", { lang });
  show(
    w.deleteAccount,
    el("p", { class: "address" }, ltr(view.email)),
    detail,
    button(w.deleteSendCode, "bad wide", async () => {
      try {
        await send();
        codePage({
          title: w.deleteAccount,
          email: view.email,
          help: w.codeHelpOnly,
          resend: send,
          check: (code) => api("/api/delete", { code, lang }),
          done: () => show(w.deleteAccount, el("p", {}, w.deleted)),
        });
      } catch (e) {
        error.textContent = message(e);
      }
    }),
    button(w.cancel, "wide", () => go("/account")),
    error,
  );
}

async function signInRoute(): Promise<void> {
  // The page of another of our sites that sent them here.
  const to = returnTo(new URLSearchParams(location.search).get("to"));
  if (!to) return signInPage({ then: () => go("/account") });
  // The site shares the cookie, so whoever is signed in here already is there.
  if (await api<Account>("/api/account").catch(() => null)) return location.replace(to);
  signInPage({ note: w.continueTo(to.hostname), to, then: () => location.replace(to) });
}

async function route(): Promise<void> {
  const app = /^\/app\/([a-z_]+)\/sign-in\/?$/.exec(location.pathname)?.[1];
  if (app !== undefined) return appPage(app);
  switch (location.pathname) {
    case "/confirm":
      return confirmPage();
    case "/delete":
      return deletePage();
    case "/sign-in":
      return signInRoute();
    default:
      return accountPage();
  }
}

const other = lang === "he" ? "en" : "he";
document.getElementById("footer")!.append(
  el(
    "button",
    {
      type: "button", class: "plain", lang: other,
      click: () => {
        saveLang(other);
        location.reload();
      },
    },
    other === "he" ? "עברית" : "English",
  ),
  el("a", { href: "https://torahlearningtools.com/privacy.html" }, w.privacy),
  el("a", { href: "mailto:admin@torahlearningtools.com" }, w.contact),
);
addEventListener("popstate", () => void route());
void route();
