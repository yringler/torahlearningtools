// FROZEN in step 0 (docs/family-app/03-plan.md §2.7). Ask the integrator to change it.

import 'dart:io' show Platform;

/// The family routes of the baalpeh Worker (docs/family-app/04-parent-auth.md §6.2). The server keeps this path
/// for as long as any app version uses it.
const familyApiBase = 'https://byheart.torahlearningtools.com/api/family/v1';

/// Where the shell reads the server's `Date` header (a HEAD request; docs/family-app/02-technical.md §4).
const serverClockUrl = 'https://torahlearningtools.com/';

/// The email features (link, Forgot PIN by code, notices), per platform:
/// `--dart-define=FAMILY_EMAIL_IOS=false` ships iOS without them if review objects (01 §7, 04 §9).
const bool emailFeaturesIos = bool.fromEnvironment('FAMILY_EMAIL_IOS', defaultValue: true);
const bool emailFeaturesAndroid = bool.fromEnvironment('FAMILY_EMAIL_ANDROID', defaultValue: true);

/// By Platform. False on any other platform (tests run on the host: inject the flag instead of reading this).
bool get emailFeaturesEnabled {
  if (Platform.isIOS) return emailFeaturesIos;
  if (Platform.isAndroid) return emailFeaturesAndroid;
  return false;
}

/// "ios" | "android": the contract's `shell.platform` and the family API's `platform`. "android" on hosts other
/// than iOS (tests).
String get shellPlatform => Platform.isIOS ? 'ios' : 'android';

/// The app version for the contract's `shell.version` and the UA suffix. Kept in sync with pubspec.yaml's
/// `version` by hand (no package_info dependency in v1).
const String appVersion = '1.0.0';

/// Appended to the WebView's default user agent (a hint only; docs/family-app/02-technical.md §3.1).
const String userAgentSuffix = ' TorahLearningToolsFamily/$appVersion';
