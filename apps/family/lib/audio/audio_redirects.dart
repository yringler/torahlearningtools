// Native audio requests follow redirects by hand, so every hop is checked against AllowedHosts before the next one is
// fetched (docs/family-app/06-allowlist.md §3.3). The player and the downloader both use this. Without it, only the
// start URL was checked: traffic.megaphone.fm and anchor.fm redirect to CDN hosts (06 §1.3).

import 'dart:async';

import 'package:http/http.dart' as http;

import '../core/allowed_hosts.dart';

/// A native audio request that was refused: an off-list hop, plain http, too many hops, or no Location.
class AudioRedirectException implements Exception {
  const AudioRedirectException(this.message);
  final String message;

  @override
  String toString() => 'AudioRedirectException: $message';
}

/// The final response of an audio request and the URL it came from.
typedef AudioResponse = ({http.StreamedResponse response, Uri url});

/// Sends a GET for [url] (which must be an audio URL), following up to [AllowedHosts.maxAudioRedirects] redirects.
/// Each hop must pass [AllowedHosts.isAudioHop]. [headers] (Range, for a download) are sent on every hop.
Future<AudioResponse> sendAudioRequest(http.Client client, Uri url, {Map<String, String> headers = const {}}) async {
  if (!AllowedHosts.isAudioUrl(url)) {
    throw AudioRedirectException('not an audio host: ${url.host}');
  }
  var current = url;
  for (var hop = 0; ; hop++) {
    final req = http.Request('GET', current)..followRedirects = false;
    req.headers.addAll(headers);
    final res = await client.send(req);
    if (!_isRedirect(res.statusCode)) return (response: res, url: current);
    unawaited(res.stream.drain<void>().catchError((_) {}));
    if (hop >= AllowedHosts.maxAudioRedirects) {
      throw AudioRedirectException('more than ${AllowedHosts.maxAudioRedirects} redirects from $url');
    }
    final location = res.headers['location'];
    if (location == null || location.isEmpty) {
      throw AudioRedirectException('redirect without a location from ${current.host}');
    }
    final next = current.resolveUri(Uri.parse(location));
    if (!AllowedHosts.isAudioHop(next)) {
      throw AudioRedirectException('redirect to a host that is not allowed: ${next.host}');
    }
    current = next;
  }
}

bool _isRedirect(int status) => status == 301 || status == 302 || status == 303 || status == 307 || status == 308;
