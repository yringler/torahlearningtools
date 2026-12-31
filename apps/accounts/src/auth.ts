import { betterAuth } from "better-auth";
import { ANDROID_ORIGINS, clientLabel } from "./apps";
import type { Env } from "./env";
import { webApps } from "./http";
import { plugins, session } from "./options";
import { reviewCode } from "./review";

export type SendCode = (to: { email: string; code: string }) => Promise<void>;

/** One better-auth per request: a Worker's bindings exist only within one. */
export function createAuth(env: Env, sendCode: SendCode = () => Promise.reject(new Error("no code is sent here"))) {
  if (!env.AUTH_SECRET || env.AUTH_SECRET.length < 32) throw new Error("AUTH_SECRET must have 32 characters or more");
  const base = env.BASE_URL;
  const domain = env.COOKIE_DOMAIN;
  const passkeys = env.PASSKEY_DOMAIN;
  return betterAuth({
    appName: "Torah Learning Tools",
    database: env.DB,
    secret: env.AUTH_SECRET,
    baseURL: base,
    basePath: "/api/auth",
    trustedOrigins: [base],
    emailAndPassword: { enabled: false },
    session,
    rateLimit: { enabled: false }, // rateLimit.ts, before anything gets here
    databaseHooks: {
      session: {
        create: {
          before: async (row, ctx) => ({ data: { ...row, client: clientLabel(ctx?.headers?.get("x-tlt-client")) } }),
        },
      },
    },
    advanced: {
      // Not better-auth's own: Missions and Kids have cookies of that name on the same parent domain.
      cookiePrefix: env.COOKIE_PREFIX,
      // Nobody needs to know from where someone signed in.
      ipAddress: { disableIpTracking: true },
      defaultCookieAttributes: { sameSite: "lax", httpOnly: true },
      ...(domain ? { crossSubDomainCookies: { enabled: true, domain } } : {}),
    },
    telemetry: { enabled: false },
    plugins: plugins({
      sendCode: ({ email, otp }) => sendCode({ email, code: otp }),
      fixedCode: (email) => reviewCode(env, email),
      passkey: {
        rpID: passkeys || new URL(base).hostname,
        rpName: "Torah Learning Tools",
        // An iOS app's own origin is that of the passkeys' domain.
        origin: [base, ...(passkeys ? [`https://${passkeys}`] : []), ...webApps(env.APP_ORIGINS), ...ANDROID_ORIGINS],
        authenticatorSelection: { residentKey: "required", userVerification: "required" },
      },
    }),
  });
}

export type Auth = ReturnType<typeof createAuth>;
