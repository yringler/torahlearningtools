// The hosts the native player and the downloader accept audio from (docs/family-app/02-technical.md §3.6): the
// Chassidus Shiurim Archive's audio policy (yringler/chassidus-archive sites/packages/data/src/audio.ts
// `audioHosts`, with the R2 host from sites/config/site.json), plus the story audio host, which is the
// rabbigoldsteinstories MEDIA_HOST (packages/config/src/sites.ts; the R2 bucket `stories`). A page can only name a
// file; the app decides whether to fetch it. Redirects from these hosts (anchor.fm → cloudfront) are followed.

/// Lowercase host names.
const Set<String> allowedAudioHosts = {
  // r2: the owner's own files
  'chassidus.torahlearningtools.com',
  // the story recordings (rabbigoldsteinstories MEDIA_HOST, R2 bucket `stories`)
  'storiesmedia.torahlearningtools.com',
  // hm
  'media.heichalapp.com',
  // otzer
  'us-east-1.linodeobjects.com',
  'otzerhachassidus.com',
  // zichronos
  'anchor.fm',
  'audio.zichronos.app',
  'traffic.megaphone.fm',
};

/// [url] is `https:` on one of [allowedAudioHosts], with no user info and the default port.
bool isAllowedAudioUrl(Uri url) =>
    url.scheme == 'https' &&
    url.userInfo.isEmpty &&
    (!url.hasPort || url.port == 443) &&
    allowedAudioHosts.contains(url.host.toLowerCase());
