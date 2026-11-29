import 'dart:io';

import 'http_get.dart';
import 'lantv_service.dart';
import 'resolved_stream.dart';

/// Turns a `lantv://<stream>` reference into a playable HLS URL. A plain GET
/// to `token.php?stream=<stream>` returns a player page whose
/// `<source src="...index.m3u8?token=...">` is the tokenised (~3 h) stream.
class LantvResolver {
  LantvResolver._();
  static final LantvResolver instance = LantvResolver._();

  // Persistent client — reused across channel switches; never closed.
  static final _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);

  static final _sourceSrc = RegExp(
    r'<source\s+src="(https?://[^"]+\.m3u8\?[^"]*token=[^"]+)"',
  );

  static bool isResolvable(String reference) =>
      reference.startsWith(LantvService.scheme);

  Future<ResolvedStream> resolve(String reference) async {
    final stream = reference.substring(LantvService.scheme.length);
    final body = await httpGetString(
      _http,
      Uri.parse('${LantvService.baseUrl}/token.php?stream=$stream'),
      referer: '${LantvService.baseUrl}/',
    );
    return parsePlayerPage(body);
  }

  /// Pure parser for a `token.php` response, unit-tested directly.
  static ResolvedStream parsePlayerPage(String body) {
    final match = _sourceSrc.firstMatch(body);
    if (match == null) {
      throw const FormatException('lantv: no stream source in player page');
    }
    final url = match.group(1)!;
    final token = Uri.parse(url).queryParameters['token']!;
    return ResolvedStream(url: url, expiresAt: flussonicTokenExpiry(token));
  }
}
