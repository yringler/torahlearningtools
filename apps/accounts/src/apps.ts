/** The apps and sites that sign people in here. Their names are shown in emails and in the list of devices. */
export const APPS = {
  archive: "Chassidus Archive",
  emunas: "Emunas",
  shaar_hayichud: "Shaar HaYichud",
  accounts: "Torah Learning Tools",
} as const;
export type AppId = keyof typeof APPS;

const PLATFORMS = { android: "Android", ios: "iPhone or iPad", web: "Web" } as const;

export const isApp = (id: unknown): id is AppId => typeof id === "string" && Object.hasOwn(APPS, id);

/** "Emunas, Android" from the `x-tlt-client: emunas/android` header; for anything else, this site in a browser. */
export function clientLabel(header: string | null | undefined): string {
  const [app, platform] = (header ?? "").split("/");
  const p = platform !== undefined && Object.hasOwn(PLATFORMS, platform) ? PLATFORMS[platform as keyof typeof PLATFORMS] : "Web";
  return `${isApp(app) ? APPS[app] : APPS.accounts}, ${p}`;
}

/**
 * The phone apps that may use this login's passkeys. Android knows an app by its applicationId and the SHA-256 of the key
 * that Google Play signs it with (Play Console: Test and release, App integrity, App signing), iOS by the team and the
 * bundle id. After a change here run `npm run app-links`: the sites the passkeys are for say the same (scripts/app-links.mjs).
 */
export const PHONE_APPS: Record<Exclude<AppId, "accounts">, { android: { package: string; sha256: string[] }; ios: string }> = {
  archive: {
    android: {
      package: "com.torahlearningtools.archive",
      sha256: ["E8:29:9C:A2:D5:50:B3:5C:98:D7:47:CF:56:71:AD:9C:31:B8:9E:3E:1B:FF:29:7D:1B:C3:E1:53:87:6F:00:60"],
    },
    ios: "25U5MTYA8U.com.torahlearningtools.archive",
  },
  emunas: {
    android: {
      package: "com.emunas.app",
      sha256: ["2E:DD:6D:F4:E6:2C:67:5C:91:D6:45:11:72:8A:EF:3D:49:B9:5A:42:BC:5C:1D:B6:B1:DA:2D:A8:65:E7:00:A0"],
    },
    ios: "25U5MTYA8U.com.emunas.app",
  },
  shaar_hayichud: {
    android: {
      package: "org.yrappdev.shaar_hayichud",
      sha256: ["2B:42:D6:0E:9E:C5:E8:D9:64:F6:7D:B9:54:DB:15:7B:1B:00:12:DC:54:E5:82:03:BE:93:2F:9D:16:62:9B:1B"],
    },
    ios: "25U5MTYA8U.org.yrappdev.shaarhayichud",
  },
};

/**
 * Where a link in an email opens an app: each has an address of its own here, so that a phone with two of them opens the
 * right one. Only an app that says it can open it is sent one. In the apps' manifests and in Apple's file: never change it.
 */
export const appLinkPath = (id: string): string => `/app/${id}/sign-in`;

export const isPhoneApp = (id: string): id is keyof typeof PHONE_APPS => Object.hasOwn(PHONE_APPS, id);

/** What an Android app's passkeys give as their origin: its signing key's hash. (An iOS app's is the passkeys' domain.) */
export const ANDROID_ORIGINS: string[] = Object.values(PHONE_APPS).flatMap(({ android }) =>
  android.sha256.map((hex) => {
    const bytes = hex.split(":").map((pair) => String.fromCharCode(parseInt(pair, 16)));
    return `android:apk-key-hash:${btoa(bytes.join("")).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "")}`;
  }),
);
