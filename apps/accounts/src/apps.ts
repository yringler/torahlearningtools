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
