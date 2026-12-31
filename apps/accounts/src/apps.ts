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
 * that Google Play signs it with. That is up to three keys: a post-quantum and a classical one for Android 17 and later, and
 * another classical one for the versions before (Play Console: Protected with Play, Play app signing, with the "previous"
 * keys, or `certificateSha256Hash` in the Play API's generatedapks.list); the first here is the post-quantum one, the third the
 * one for before 17. iOS goes by the team and the bundle id. After a change here run `npm run app-links`: the sites the
 * passkeys are for say the same (scripts/app-links.mjs).
 */
export const PHONE_APPS: Record<Exclude<AppId, "accounts">, { android: { package: string; sha256: string[] }; ios: string }> = {
  archive: {
    android: {
      package: "com.torahlearningtools.archive",
      sha256: [
        "E8:29:9C:A2:D5:50:B3:5C:98:D7:47:CF:56:71:AD:9C:31:B8:9E:3E:1B:FF:29:7D:1B:C3:E1:53:87:6F:00:60",
        "F7:5D:B4:0C:C0:57:D9:DA:45:E2:37:A9:DD:61:1D:C0:2A:6A:D4:6C:D8:E6:61:34:CA:23:57:8E:8B:23:90:1D",
        "BE:4C:5E:C8:C6:D3:C7:F0:23:4D:BF:3C:5B:CE:AB:2E:E2:14:D7:CE:32:F0:A9:7A:E0:9A:F7:65:F8:64:9B:80",
      ],
    },
    ios: "25U5MTYA8U.com.torahlearningtools.archive",
  },
  emunas: {
    android: {
      package: "com.emunas.app",
      sha256: [
        "2E:DD:6D:F4:E6:2C:67:5C:91:D6:45:11:72:8A:EF:3D:49:B9:5A:42:BC:5C:1D:B6:B1:DA:2D:A8:65:E7:00:A0",
        "11:E8:2B:9C:96:AB:FD:93:55:4D:4B:68:23:63:DF:82:18:4E:28:EE:61:2D:D0:DA:FA:E1:BE:77:69:7D:A1:CB",
        "18:97:7F:86:A8:82:18:37:F0:8A:0C:C8:AE:23:D4:24:97:17:8A:83:2F:B8:1B:B7:8E:DA:37:3F:1E:75:F6:20",
      ],
    },
    ios: "25U5MTYA8U.com.emunas.app",
  },
  shaar_hayichud: {
    android: {
      package: "org.yrappdev.shaar_hayichud",
      sha256: [
        "2B:42:D6:0E:9E:C5:E8:D9:64:F6:7D:B9:54:DB:15:7B:1B:00:12:DC:54:E5:82:03:BE:93:2F:9D:16:62:9B:1B",
        "D9:71:93:49:11:C8:B3:E4:4A:C1:A3:C6:60:02:9C:50:C3:EA:BB:07:77:6E:46:CF:48:FF:17:93:74:B9:EB:F8",
        "F6:93:D9:99:CC:1D:48:3B:41:8C:90:1D:01:BD:99:1E:68:78:2B:04:0E:0B:7A:D4:64:7B:3A:30:8B:E0:CD:10",
      ],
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
