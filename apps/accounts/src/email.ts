import type { Env } from "./env";
import { HttpError } from "./http";

export type Lang = "en" | "he";
export type CodePurpose = "sign-in" | "confirm" | "delete";

/** What a link in the email signs in. */
export type LinkTo = "browser" | "app";

export interface Email {
  subject: string;
  text: string;
  html: string;
}

const escape = (s: string): string =>
  s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c] ?? c);

type Part = { p: string } | { code: string } | { button: string; href: string };

function render(lang: Lang, subject: string, parts: Part[]): Email {
  const he = lang === "he";
  const html = parts.map((x) => {
    // No spaces in the digits, so that copying takes the code whole.
    if ("code" in x) {
      return `<p dir="ltr" style="margin:0 0 20px;font-size:34px;font-weight:700;letter-spacing:6px;text-align:${he ? "right" : "left"}">${escape(x.code)}</p>`;
    }
    if ("button" in x) {
      return `<p style="margin:0 0 20px"><a href="${escape(x.href)}" style="display:inline-block;padding:13px 26px;border-radius:8px;background:#7a4a12;color:#ffffff;font-weight:700;text-decoration:none">${escape(x.button)}</a></p>`;
    }
    return `<p style="margin:0 0 16px">${escape(x.p)}</p>`;
  });
  return {
    subject,
    text: parts.map((x) => ("p" in x ? x.p : "code" in x ? x.code : `${x.button}: ${x.href}`)).join("\n\n") + "\n",
    html: `<!doctype html><html lang="${lang}" dir="${he ? "rtl" : "ltr"}"><head><meta charset="utf-8"><title>${escape(subject)}</title></head><body style="margin:0;padding:24px;background:#ffffff;color:#222222;font:17px/1.5 system-ui,Arial,sans-serif"><div style="max-width:30rem;margin:0 auto">${html.join("")}</div></body></html>`,
  };
}

export function codeEmail(o: { lang: Lang; purpose: CodePurpose; code: string; app: string; link?: { to: LinkTo; href: string } | undefined }): Email {
  const { code, app, link } = o;
  if (o.lang === "he") {
    const end: Part[] = [
      { p: "אין למסור את הקוד לאיש. אם לא ביקשת קוד, אפשר להתעלם מהודעה זו." },
      ...(o.purpose === "sign-in" ? [{ p: `הכניסה אל \u2068${app}\u2069 היא בחשבון Torah Learning Tools.` }] : []),
    ];
    const subject = o.purpose === "delete" ? `קוד למחיקת החשבון: ${code}` : `קוד הכניסה: ${code}`;
    if (link?.to === "app") {
      return render("he", subject, [
        { p: `כניסה אל \u2068${app}\u2069, בטלפון או בטאבלט שבו התבקשה:` },
        { button: "כניסה", href: link.href },
        { p: "או בהקלדת הקוד במסך שבו התבקש:" },
        { code },
        { p: "הכפתור והקוד תקפים ל־15 דקות." },
        ...end,
      ]);
    }
    return render("he", subject, [
      { p: o.purpose === "delete" ? "הקוד למחיקת החשבון:" : o.purpose === "confirm" ? "הקוד לאישור הזהות:" : `הקוד לכניסה אל \u2068${app}\u2069:` },
      { code },
      { p: "יש להקליד אותו במסך שבו התבקש. הקוד תקף ל־15 דקות." },
      ...(link ? [{ p: "אפשר גם להיכנס בלחיצה על הכפתור, בדפדפן שבו הוא נפתח:" }, { button: "כניסה", href: link.href }] : []),
      ...end,
    ]);
  }
  const subject = o.purpose === "delete" ? `${code} is your code to delete your account` : `${code} is your sign-in code`;
  const end: Part[] = [
    { p: "Never give this code to anyone. If you didn't ask for it, you can ignore this email." },
    ...(o.purpose === "sign-in" ? [{ p: `${app} uses a Torah Learning Tools account.` }] : []),
  ];
  if (link?.to === "app") {
    return render("en", subject, [
      { p: `Sign in to ${app}, on the phone or tablet where you asked to:` },
      { button: "Sign in", href: link.href },
      { p: "Or type this code on the screen where you asked for it:" },
      { code },
      { p: "The button and the code work for 15 minutes." },
      ...end,
    ]);
  }
  return render("en", subject, [
    { p: o.purpose === "delete" ? "Your code to delete your account:" : o.purpose === "confirm" ? "Your code to confirm it's you:" : `Your code to sign in to ${app}:` },
    { code },
    { p: "Type it on the screen where you asked for it. It works for 15 minutes." },
    ...(link ? [{ p: "Or sign in with this button, in the browser where you open it:" }, { button: "Sign in", href: link.href }] : []),
    ...end,
  ]);
}

export function deletedEmail(lang: Lang, contact: string): Email {
  return lang === "he"
    ? render("he", "החשבון נמחק", [
        { p: "חשבון Torah Learning Tools וכל מה שנשמר בו נמחקו." },
        { p: `אם המחיקה לא נעשתה על ידך, אפשר לכתוב אל \u2066${contact}\u2069.` },
      ])
    : render("en", "Your account was deleted", [
        { p: "Your Torah Learning Tools account and everything saved in it were deleted." },
        { p: `If this wasn't you, write to ${contact}.` },
      ]);
}

/** To ourselves. The text can hold what a stranger wrote: it is shown as text, and no more than so much of it. */
export function noticeEmail(subject: string, text: string): Email {
  return render("en", subject.replace(/\s+/g, " ").slice(0, 150), text.slice(0, 20_000).split(/\n{2,}/).map((p) => ({ p })));
}

export async function sendEmail(env: Env, to: string, email: Email): Promise<void> {
  if (!env.RESEND_API_KEY) {
    if (new URL(env.BASE_URL).hostname !== "localhost") {
      console.error("RESEND_API_KEY is not set");
      throw new HttpError(502, "email_failed");
    }
    console.log(`email to ${to}: ${email.subject}\n${email.text}`);
    return;
  }
  const res = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${env.RESEND_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: env.EMAIL_FROM, to: [to], reply_to: env.CONTACT_EMAIL, ...email }),
  });
  if (!res.ok) {
    // Resend's own error, never what was in the email.
    console.error(`resend ${res.status} ${(await res.text().catch(() => "")).slice(0, 300)}`);
    throw new HttpError(502, "email_failed");
  }
}
