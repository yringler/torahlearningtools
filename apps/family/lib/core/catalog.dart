// FROZEN in step 0 (docs/family-app/03-plan.md §2.1). Ask the integrator to change it.

/// Every tool the app knows. The enum name is the contract's `ToolId` string and the settings JSON key.
enum ToolId { byheart, flashcards, kidsstories, bedtimestories, storylibrary }

class ToolInfo {
  const ToolInfo({
    required this.id,
    required this.name,
    required this.hebrew,
    required this.tagline,
    required this.homeUrl,
    required this.defaultEnabled,
    required this.streams,
    required this.settingKeys,
  });

  final ToolId id;
  final String name, hebrew, tagline;

  /// `https://<host>/`
  final Uri homeUrl;

  /// storylibrary: false
  final bool defaultEnabled;

  /// Story tools: need the network every time.
  final bool streams;

  /// The Tier-1 setting keys the shell can send (contract `settings` keys).
  /// byheart: deviceChild, guestAllowed, libraryShown; flashcards: listsOpenUpTo, lockMix.
  final Set<String> settingKeys;

  String get host => homeUrl.host;
  String get origin => 'https://$host';
}

/// Raised when a tool is added to [catalog]. Devices set up with an older catalog get the new tool switched off
/// (FamilySettings.withCatalogUpgrade).
const int catalogVersion = 1;

/// Setting keys (also the keys of `ToolSettings.prefs` and of the contract's settings objects).
abstract final class SettingKey {
  static const deviceChild = 'deviceChild';
  static const guestAllowed = 'guestAllowed';
  static const libraryShown = 'libraryShown';
  static const listsOpenUpTo = 'listsOpenUpTo';
  static const lockMix = 'lockMix';
}

/// In catalog order (the Home order). Hosts as in docs/family-app/02-technical.md §5.2.
///
/// `final`, not `const` as sketched in 03 §2.1: `Uri` has no const constructor.
final List<ToolInfo> catalog = List.unmodifiable(<ToolInfo>[
  ToolInfo(
    id: ToolId.byheart,
    name: 'By Heart',
    hebrew: 'בַּעַל פֶּה',
    tagline: 'Learn mishnayos by heart, one piece at a time.',
    homeUrl: Uri.parse('https://byheart.torahlearningtools.com/'),
    defaultEnabled: true,
    streams: false,
    settingKeys: {SettingKey.deviceChild, SettingKey.guestAllowed, SettingKey.libraryShown},
  ),
  ToolInfo(
    id: ToolId.flashcards,
    name: 'Cheder Flashcards',
    hebrew: 'חֵדֶר',
    tagline: 'Hebrew words from Chumash, one card at a time.',
    homeUrl: Uri.parse('https://chederflashcards.torahlearningtools.com/'),
    defaultEnabled: true,
    streams: false,
    settingKeys: {SettingKey.listsOpenUpTo, SettingKey.lockMix},
  ),
  ToolInfo(
    id: ToolId.kidsstories,
    name: 'Kids’ Stories',
    hebrew: 'סִפּוּרִים',
    tagline: 'Stories from Uncle Yossi and Rabbi Goldstein. Tap and listen.',
    homeUrl: Uri.parse('https://kidsstories.torahlearningtools.com/'),
    defaultEnabled: true,
    streams: true,
    settingKeys: {},
  ),
  ToolInfo(
    id: ToolId.bedtimestories,
    name: 'Bedtime Stories',
    hebrew: 'לַיְלָה טוֹב',
    tagline: 'Press play once for gentle stories that end quietly.',
    homeUrl: Uri.parse('https://bedtimestories.torahlearningtools.com/'),
    defaultEnabled: true,
    streams: true,
    settingKeys: {},
  ),
  ToolInfo(
    id: ToolId.storylibrary,
    name: 'Story Library',
    hebrew: 'סִפְרִיָּה',
    tagline: 'The full story archive, with search.',
    homeUrl: Uri.parse('https://storylibrary.torahlearningtools.com/'),
    defaultEnabled: false,
    streams: true,
    settingKeys: {},
  ),
]);

final Map<ToolId, ToolInfo> _byId = {for (final t in catalog) t.id: t};
final Map<String, ToolId> _byHost = {for (final t in catalog) t.host: t.id};

ToolInfo toolInfo(ToolId id) => _byId[id]!;

/// The catalog tool served from exactly [host] (case-insensitive), or null.
ToolId? toolForHost(String host) => _byHost[host.toLowerCase()];

/// The contract/JSON name of [id] (`ToolId.byheart` → "byheart").
String toolKey(ToolId id) => id.name;

/// The tool for a contract/JSON name, or null for an unknown one (e.g. a tool from a newer app version).
ToolId? toolIdFromKey(String key) {
  for (final id in ToolId.values) {
    if (id.name == key) return id;
  }
  return null;
}

/// The legal pages that open inside any tool's WebView (as in the Android wrapper): https only, host
/// torahlearningtools.com, path /privacy, /privacy.html, /delete-account or /delete-account.html (a query or
/// fragment is fine).
bool isInAppPage(Uri uri) {
  if (uri.scheme != 'https' || uri.host.toLowerCase() != 'torahlearningtools.com') return false;
  if (uri.hasPort && uri.port != 443) return false;
  if (uri.userInfo.isNotEmpty) return false;
  return const {'/privacy', '/privacy.html', '/delete-account', '/delete-account.html'}.contains(uri.path);
}
