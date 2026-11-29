import 'dart:io';

import '../models/channel.dart';
import 'http_get.dart';

/// Scrapes channels from the "Live TV" web panel on the local network at
/// [baseUrl]. Every channel is an `<a class="card">` in the index HTML whose
/// `href` is `/token.php?stream=<id>`; the playable URL carries a short-lived
/// Flussonic token, so channels are stored as `lantv://<id>` references and
/// resolved at play time by [LantvResolver].
///
/// Silently returns an empty list when the server is unreachable — this
/// source is optional and should never block bootstrap or show an error
/// when the device is off that network.
class LantvService {
  LantvService._();
  static final LantvService instance = LantvService._();

  static const baseUrl = 'http://172.16.50.5';
  static const scheme = 'lantv://';

  static final _card = RegExp(r'<a class="card"[^>]*>.*?</a>', dotAll: true);
  static final _name = RegExp(r'data-name="([^"]+)"');
  static final _category = RegExp(r'data-category="([^"]*)"');
  static final _stream = RegExp(r'href="/token\.php\?stream=([^"]+)"');
  static final _logo = RegExp(r'<img[^>]*\ssrc="([^"]+)"');

  Future<List<Channel>> fetchChannels() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final html = await httpGetString(
        client,
        Uri.parse('$baseUrl/'),
        bodyTimeout: const Duration(seconds: 8),
      );
      return parseIndex(html);
    } catch (_) {
      // Server unreachable or response malformed — not an error condition.
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  /// Pure parser for the index page, unit-tested directly.
  static List<Channel> parseIndex(String html) {
    final base = Uri.parse('$baseUrl/');
    final channels = <Channel>[];
    for (final m in _card.allMatches(html)) {
      final card = m.group(0)!;
      final name = _name.firstMatch(card)?.group(1);
      // Kept percent-encoded: it is sent back verbatim as the query value.
      final stream = _stream.firstMatch(card)?.group(1);
      if (name == null || stream == null) continue;
      final category = _category.firstMatch(card)?.group(1);
      final logo = _logo.firstMatch(card)?.group(1);
      channels.add(
        Channel(
          id: 'lantv-${Uri.decodeComponent(stream)}',
          name: name,
          url: '$scheme$stream',
          logo: logo == null ? null : base.resolve(logo).toString(),
          group: category == null || category.isEmpty
              ? null
              : category[0].toUpperCase() + category.substring(1),
        ),
      );
    }
    return channels;
  }
}
