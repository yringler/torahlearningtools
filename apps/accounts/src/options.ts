/** What of better-auth's setup decides its tables: read by auth.ts, and by scripts/schema.mjs, which writes them. */
import { passkey, type PasskeyOptions } from "@better-auth/passkey";
import { bearer } from "better-auth/plugins/bearer";
import { emailOTP, type EmailOTPOptions } from "better-auth/plugins/email-otp";

export const CODE_TTL_SEC = 15 * 60;
export const CODE_TRIES = 5;

export const session = {
  expiresIn: 180 * 24 * 3600,
  updateAge: 24 * 3600,
  // Adding a passkey needs a sign-in this recent: whoever holds an unlocked shared tablet must not add theirs.
  freshAge: 15 * 60,
  additionalFields: { client: { type: "string", required: false, input: false } },
} as const;

export const plugins = (o: { sendCode: EmailOTPOptions["sendVerificationOTP"]; fixedCode?: (email: string) => string | undefined; passkey: PasskeyOptions }) => [
  emailOTP({
    otpLength: 6,
    expiresIn: CODE_TTL_SEC,
    allowedAttempts: CODE_TRIES,
    // "Send again" sends the same code, so that the one in either email works; it can't be hashed then.
    resendStrategy: "reuse",
    storeOTP: "encrypted",
    sendVerificationOTP: o.sendCode,
    // Undefined leaves it to better-auth, which makes a random one.
    generateOTP: ({ email }) => o.fixedCode?.(email),
  }),
  passkey(o.passkey),
  bearer({ requireSignature: true }),
];
