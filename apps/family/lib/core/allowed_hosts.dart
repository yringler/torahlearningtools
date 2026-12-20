// The one list of everything the app's WebViews and native player may load (docs/family-app/06-allowlist.md §3.1).
// Build-time constants, read by the navigation policy, the injected page policy (CSP), the native audio player and
// the downloader. Nothing else in lib/ names a host. Lowercase host names.

import 'catalog.dart';

abstract final class AllowedHosts {
  /// The owner's registrable domains. Every host under them (the apex and any subdomain) may load in a tool's view:
  /// the tool pages, the owner's other sites (rabbigoldsteinstories, kids, missions) and the in-app legal pages.
  /// iOS App-Bound Domains takes the same two registrable domains (ios/Runner/Info.plist).
  static const ownerDomains = {'torahlearningtools.com', 'shaarhayichudresources.com'};

  /// Audio the app plays or downloads, natively or in a tool's WebView. The Chassidus Shiurim Archive's audio policy
  /// (yringler/chassidus-archive sites/packages/data/src/audio.ts `audioHosts`, with the R2 host from
  /// sites/config/site.json), plus the story audio host (rabbigoldsteinstories MEDIA_HOST, the R2 bucket `stories`).
  /// A page can only name a file; the app decides whether to fetch it. `test/core/allowed_hosts_test.dart` pins this
  /// set to a snapshot of the archive's live `play_bases`.
  static const audioHosts = {
    // r2: the owner's own files
    'chassidus.torahlearningtools.com',
    // the story recordings and the story HLS streams (hls.js XHR, so also in connect-src)
    'storiesmedia.torahlearningtools.com',
    // hm
    'media.heichalapp.com',
    // otzer
    'us-east-1.linodeobjects.com',
    'otzerhachassidus.com',
    // zichronos (anchor.fm is the Spotify-hosted feed; it redirects to the CDN below)
    'anchor.fm',
    'audio.zichronos.app',
    'traffic.megaphone.fm',
  };

  /// CDN hosts that the audio hosts above redirect to (live probes, 2026-12-20: traffic.megaphone.fm to
  /// dcs-cached.megaphone.fm; anchor.fm to a per-account CloudFront name). Only as hops of an audio request, never as
  /// the start of one (see [isAudioHop]).
  static const audioRedirectHosts = {'dcs-cached.megaphone.fm', 'd3ctxlq1ktw2nl.cloudfront.net'};

  /// Subresources a tool page may fetch (script, XHR/fetch). Owner stats only: the tracker snippet returns early in
  /// the app (TLTFamily is defined), but the fallback path loads it.
  static const subresourceHosts = {'stats.torahlearningtools.com'};

  /// Hops followed when a native audio request redirects (06-allowlist.md §3.3).
  static const maxAudioRedirects = 5;

  // Frames: only the tool's own origin (frame-src 'self'). Turnstile (challenges.cloudflare.com) is on no list: it
  // stays blocked (docs/family-app/02-technical.md §6).

  /// Every host of every catalog tool (the extra hosts included).
  static Set<String> get toolHosts => {for (final t in catalog) ...t.hosts};

  /// [host] is one of the owner's domains or a subdomain of one, case-insensitively.
  static bool isOwnerHost(String host) {
    final h = host.toLowerCase();
    for (final d in ownerDomains) {
      if (h == d || h.endsWith('.$d')) return true;
    }
    return false;
  }

  /// [url] may load as a main-frame page in a tool's view (after the tool-switch rules of nav_policy): https on an
  /// owner host, default port, no user info.
  static bool isOwnerPage(Uri url) => _httpsDefault(url) && isOwnerHost(url.host);

  /// [url] is an audio file the app starts or downloads: https on an [audioHosts] host, default port, no user info.
  static bool isAudioUrl(Uri url) => _httpsDefault(url) && audioHosts.contains(url.host.toLowerCase());

  /// [url] is a legitimate hop of an audio request: an audio host or one of the CDN hosts.
  static bool isAudioHop(Uri url) =>
      _httpsDefault(url) &&
      (audioHosts.contains(url.host.toLowerCase()) || audioRedirectHosts.contains(url.host.toLowerCase()));

  static bool _httpsDefault(Uri url) =>
      url.scheme == 'https' && url.userInfo.isEmpty && (!url.hasPort || url.port == 443) && url.host.isNotEmpty;

  /// The document-start policy for a tool page (injected_script.dart): every resource type is confined to the owner's
  /// own origin and the lists above. `blob:` is for hls.js and its worker; `'unsafe-inline'` is for the tools' own
  /// inline scripts and styles (not verified one by one, see 06-allowlist.md §3.3). Applied only to the tools'
  /// origins: an owner page outside the catalog gets no policy from the shell.
  static String pageCsp() {
    String hosts(Iterable<String> hs) => [for (final h in hs) 'https://$h'].join(' ');
    final media = hosts({...audioHosts, ...audioRedirectHosts});
    final subs = hosts(subresourceHosts);
    return [
      "default-src 'self' blob: data:",
      "script-src 'self' 'unsafe-inline' blob: $subs",
      "style-src 'self' 'unsafe-inline'",
      "img-src 'self' data: blob:",
      "font-src 'self' data:",
      "media-src 'self' blob: $media",
      "connect-src 'self' blob: $subs ${hosts(audioHosts)}",
      "worker-src 'self' blob:",
      "frame-src 'self'",
      "object-src 'none'",
    ].join('; ');
  }
}
