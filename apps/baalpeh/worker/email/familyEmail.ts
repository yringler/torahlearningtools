/**
 * The family app's six emails (docs/family-app/04-parent-auth.md §5.8, §6.5). Each names the device label, the
 * masked address it was sent to and the time in the parent's tz (UTC when unknown). None has a link: codes are typed
 * in the app. The label was cleaned by the validator; headerSafe guards the subject again and cardHtml escapes the
 * HTML. Never log the code emails' content.
 */
import { FAMILY } from "../../shared/api";
import { headerSafe } from "./html";
import { cardHtml, formatWhen, type Block, type EmailContent } from "./layout";

const BRAND = "Torah Learning Tools";
const CODE_RULES = `Only the newest code works. It expires in ${FAMILY.CODE_TTL_SEC / 60} minutes.`;

interface Common {
  /** Device label, already cleaned by the validator. */
  label: string;
  /** Masked address the email goes to, e.g. "y•••@gmail.com". */
  sentTo: string;
  at: number;
  tz: string | undefined;
}

function spaced(code: string): string {
  return `${code.slice(0, 3)} ${code.slice(3)}`;
}

function sentToLine(sentTo: string): string {
  return `Sent to ${sentTo} by the ${BRAND} app.`;
}

/** Text and HTML from one list of blocks: h → title, code → the spaced code, the rest as paragraphs. */
function build(subject: string, blocks: Block[]): EmailContent {
  const text =
    blocks
      .map((b) => ("h" in b ? b.h : "p" in b ? b.p : "small" in b ? b.small : "code" in b ? `    ${b.code}` : ""))
      .join("\n\n") + "\n";
  return { subject: headerSafe(subject), text, html: cardHtml(headerSafe(subject), blocks, undefined, "family") };
}

/** #1, /link/start: the code that links this address to the device. */
export function familyLinkCodeEmail(i: Common & { code: string }): EmailContent {
  const { time, zone } = formatWhen(i.at, i.tz);
  return build(`${i.code} is your ${BRAND} code`, [
    { h: `Link this email to ${i.label}` },
    { p: `Someone asked on ${time} (${zone}) to link this email address to "${i.label}" in the ${BRAND} app. Type this code in the app on that device:` },
    { code: spaced(i.code) },
    { small: CODE_RULES },
    { small: "Once linked, this address gets a code if the parent PIN is forgotten, and an email whenever the PIN changes. We use it for nothing else." },
    { small: "If you didn't ask for this, ignore this email. Nothing is linked unless the code is typed on that device." },
    { small: sentToLine(i.sentTo) },
  ]);
}

/** #2, /recover/start: the code that lets the device choose a new PIN. */
export function familyRecoverCodeEmail(i: Common & { code: string }): EmailContent {
  const { time, zone } = formatWhen(i.at, i.tz);
  // "code" in the subject, with the digits first: mail apps offer to copy a code they can spot in the notification.
  return build(`${i.code} is your code to reset the parent PIN on ${i.label}`, [
    { h: `Reset the parent PIN on ${i.label}` },
    { p: `Someone tapped Forgot PIN on "${i.label}" on ${time} (${zone}). Type this code on that device to choose a new parent PIN:` },
    { code: spaced(i.code) },
    { small: CODE_RULES },
    { p: "If it wasn't you, don't share this code; a child may be trying to get into the parent area. Ignore it and nothing changes." },
    { small: sentToLine(i.sentTo) },
  ]);
}

/** #3, /recover/confirm: sent before the server lets the device set the new PIN. */
export function familyPinResetEmail(i: Common): EmailContent {
  const { time, zone } = formatWhen(i.at, i.tz);
  return build("Your parent PIN was reset", [
    { h: "Your parent PIN was reset" },
    { p: `The parent PIN on "${i.label}" was reset on ${time} (${zone}) with a code emailed to ${i.sentTo}. The old PIN no longer works.` },
    { p: "If this was you, there's nothing to do." },
    { p: `If it wasn't, someone who can read this inbox used the code. Tap Forgot PIN on ${i.label} to choose a new PIN, and if a child can read this inbox, turn off "Allow PIN reset by email" in the parent area.` },
    { small: sentToLine(i.sentTo) },
  ]);
}

/** #4, /notices pin_changed: the app saves the new PIN only after this was sent. */
export function familyPinChangedEmail(i: Common): EmailContent {
  const { time, zone } = formatWhen(i.at, i.tz);
  return build("Your parent PIN was changed", [
    { h: "Your parent PIN was changed" },
    { p: `The parent PIN on "${i.label}" was changed in the parent area on ${time} (${zone}).` },
    { p: "If this was you, there's nothing to do." },
    { p: `If it wasn't, someone who knew the PIN changed it. Tap Forgot PIN on ${i.label} to choose a new one.` },
    { small: sentToLine(i.sentTo) },
  ]);
}

/** #5, /notices pin_guessing: best effort, at most one a day per device. */
export function familyPinGuessingEmail(i: Common & { wrongTries: number | undefined }): EmailContent {
  const { time, zone } = formatWhen(i.at, i.tz);
  const tries = i.wrongTries !== undefined ? `${i.wrongTries} wrong parent PIN tries in a row` : "Many wrong parent PIN tries in a row";
  return build(`Someone is guessing the parent PIN on ${i.label}`, [
    { h: "Someone is guessing the parent PIN" },
    { p: `${tries} on "${i.label}", the latest on ${time} (${zone}).` },
    { p: "Nothing in the parent area was opened or changed. The app waits longer after each wrong try. If you think a child saw the PIN, choose a new one in the parent area." },
    { small: "We send this at most once a day for each device." },
    { small: sentToLine(i.sentTo) },
  ]);
}

/** #6, DELETE /device: best effort. */
export function familyRemovedEmail(i: Common): EmailContent {
  const { time, zone } = formatWhen(i.at, i.tz);
  return build("This email was removed", [
    { h: "This email was removed" },
    { p: `This email address was removed from ${BRAND} on "${i.label}" on ${time} (${zone}). You won't get PIN codes or notices for that device any more.` },
    { p: "If it wasn't you, someone with the parent PIN removed it. You can add your email again in the app's parent area." },
    { small: sentToLine(i.sentTo) },
  ]);
}
