/// Every tool the app knows. The enum name is the contract's `ToolId` string and the settings JSON key.
enum ToolId {
  byheart,
  flashcards,
  kidsstories,
  bedtimestories,
  storylibrary,
  shiurim,
  shiurimexplore,
  shiurimcollections,
}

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
    this.extraHosts = const {},
    this.nativeAudio = false,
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

  /// Hosts besides [host] that open inside this tool (lowercase). A host belongs to one tool only.
  final Set<String> extraHosts;

  /// The app plays this tool's audio natively and keeps its downloads (contract `TLTFamily.audio`,
  /// docs/family-app/02-technical.md §3.6). The shiurim tools and the story tools. A story page that has not
  /// shipped the native adapter yet plays in its own WebView, as before (the shell pauses it when hidden).
  final bool nativeAudio;

  /// The host of [homeUrl].
  String get host => homeUrl.host;

  /// `https://<host>` of [homeUrl].
  String get origin => 'https://$host';

  /// [host] first, then [extraHosts].
  Set<String> get hosts => {host, ...extraHosts};

  /// `https://<host>` for each of [hosts].
  Set<String> get origins => {for (final h in hosts) 'https://$h'};
}

/// Raised when a tool is added to [catalog]. Devices set up with an older catalog get the new tool switched off
/// (FamilySettings.withCatalogUpgrade).
const int catalogVersion = 2;

/// Setting keys (also the keys of `ToolSettings.prefs` and of the contract's settings objects).
abstract final class SettingKey {
  static const deviceChild = 'deviceChild';
  static const guestAllowed = 'guestAllowed';
  static const libraryShown = 'libraryShown';
  static const listsOpenUpTo = 'listsOpenUpTo';
  static const lockMix = 'lockMix';
  static const downloads = 'downloads';
  static const backgroundAudio = 'backgroundAudio';
}

/// The setting keys of the tools with [ToolInfo.nativeAudio] (the shiurim and story tools).
const Set<String> audioSettingKeys = {SettingKey.downloads, SettingKey.backgroundAudio};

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
    settingKeys: audioSettingKeys,
    nativeAudio: true,
  ),
  ToolInfo(
    id: ToolId.bedtimestories,
    name: 'Bedtime Stories',
    hebrew: 'לַיְלָה טוֹב',
    tagline: 'Press play once for gentle stories that end quietly.',
    homeUrl: Uri.parse('https://bedtimestories.torahlearningtools.com/'),
    defaultEnabled: true,
    streams: true,
    settingKeys: audioSettingKeys,
    nativeAudio: true,
  ),
  ToolInfo(
    id: ToolId.storylibrary,
    name: 'Story Library',
    hebrew: 'סִפְרִיָּה',
    tagline: 'The full story archive, with search.',
    homeUrl: Uri.parse('https://storylibrary.torahlearningtools.com/'),
    defaultEnabled: false,
    streams: true,
    settingKeys: audioSettingKeys,
    nativeAudio: true,
  ),
  // The Chassidus Shiurim Archive (yringler/chassidus-archive, sites/config/site.json). Four sites that link to each
  // other; a link from one of these tools to another switches tools. The landing page belongs to the archive tool.
  ToolInfo(
    id: ToolId.shiurim,
    name: 'Chassidus Shiurim Archive',
    hebrew: 'שִׁעוּרִים',
    tagline: 'Over 30,000 recorded shiurim in Chassidus. Search, browse by sefer, speaker and date, and listen.',
    homeUrl: Uri.parse('https://shiurim.torahlearningtools.com/'),
    extraHosts: {'archive.shiurim.torahlearningtools.com'},
    defaultEnabled: false,
    streams: true,
    settingKeys: audioSettingKeys,
    nativeAudio: true,
  ),
  ToolInfo(
    id: ToolId.shiurimexplore,
    name: 'Explore the Shiurim',
    hebrew: 'סַיָּר',
    tagline: 'The shiurim archive as a map: today’s learning, seforim, speakers and a timeline.',
    homeUrl: Uri.parse('https://explore.shiurim.torahlearningtools.com/'),
    defaultEnabled: false,
    streams: true,
    settingKeys: audioSettingKeys,
    nativeAudio: true,
  ),
  ToolInfo(
    id: ToolId.shiurimcollections,
    name: 'Shiurim Collections',
    hebrew: 'אוֹסָפִים',
    tagline:
        'Small sites drawn from the shiurim archive: today’s learning, a sefer start to finish, the Rebbe’s voice.',
    homeUrl: Uri.parse('https://collections.shiurim.torahlearningtools.com/'),
    defaultEnabled: false,
    streams: true,
    settingKeys: audioSettingKeys,
    nativeAudio: true,
  ),
]);

final Map<ToolId, ToolInfo> _byId = {for (final t in catalog) t.id: t};
final Map<String, ToolId> _byHost = {
  for (final t in catalog)
    for (final h in t.hosts) h: t.id,
};

ToolInfo toolInfo(ToolId id) => _byId[id]!;

/// The catalog tool that owns exactly [host] (case-insensitive), or null.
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
