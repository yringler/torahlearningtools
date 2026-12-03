# Torah Learning Tools: the family app

Flutter app (iOS and Android, `com.torahlearningtools.family`) that wraps the Torah Learning Tools web apps in a
native launcher with a parent area and time limits. Design and plan: `docs/family-app/` (start with
`03-plan.md`). The in-repo plugin is `packages/tlt_webview_bridge`.

```sh
export PATH=/opt/flutter-sdk/flutter/bin:$PATH
flutter pub get && flutter analyze && flutter test && flutter build apk --debug
```
