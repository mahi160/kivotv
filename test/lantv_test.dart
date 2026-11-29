import 'package:flutter_test/flutter_test.dart';
import 'package:kivo/services/lantv_resolver.dart';
import 'package:kivo/services/lantv_service.dart';

void main() {
  group('LantvService.parseIndex', () {
    const html =
        '<a class="card" data-name="BTV World" data-category="bangla" '
        'href="/token.php?stream=BTV%20World" target="play" '
        'aria-current="false" title="BTV World"><div class="art"><img '
        'loading="lazy" decoding="async" src="img/channels/btvworld.png" '
        'alt=""></div><span class="name">BTV World</span></a>'
        '<a class="card" data-name="HUM" data-category="other" '
        'href="/token.php?stream=HUM" target="play"><div class="art"><img '
        'src="img/channels/hum-hum-card.webp" alt=""></div></a>';

    test('extracts one channel per card with a lantv:// reference', () {
      final channels = LantvService.parseIndex(html);
      expect(channels, hasLength(2));
      final c = channels.first;
      expect(c.id, 'lantv-BTV World');
      expect(c.name, 'BTV World');
      expect(c.url, 'lantv://BTV%20World');
      expect(c.logo, 'http://172.16.50.5/img/channels/btvworld.png');
      expect(c.group, 'Bangla');
    });

    test('returns nothing for a page without cards', () {
      expect(LantvService.parseIndex('<html></html>'), isEmpty);
    });
  });

  group('LantvResolver', () {
    test('matches lantv references only', () {
      expect(LantvResolver.isResolvable('lantv://BTV'), isTrue);
      expect(LantvResolver.isResolvable('iptvidn://BTV'), isFalse);
    });

    test('returns the tokenised m3u8 and its expiry', () {
      final expiry =
          DateTime.now().add(const Duration(hours: 3)).millisecondsSinceEpoch ~/
          1000;
      final url =
          'http://172.16.50.5:8080/BTV/index.m3u8'
          '?token=aaaa-bbbb-$expiry-${expiry - 11100}';
      final body =
          '<video id="catalog-source" hidden preload="none">'
          '<source src="$url" type="application/x-mpegURL"></video>';

      final r = LantvResolver.parsePlayerPage(body);
      expect(r.url, url);
      expect(r.expiresAt, DateTime.fromMillisecondsSinceEpoch(expiry * 1000));
    });

    test('throws when the player page has no source', () {
      expect(
        () => LantvResolver.parsePlayerPage('<html>nope</html>'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
