/// A currently-playable stream URL produced by a resolver.
///
/// [expiresAt] is the moment a token in the URL expires (null when there's no
/// parseable expiry).
class ResolvedStream {
  const ResolvedStream({required this.url, this.expiresAt});

  final String url;
  final DateTime? expiresAt;
}

/// Flussonic token = `...-<expiry_unix>-<start_unix>` (trailing two integer
/// fields; leading HMAC segments are hex and never contain dashes, but we
/// parse from the right to be format-agnostic).
/// Sanity-checks the result: expiry must be in the next 6 h, otherwise
/// the field offsets are wrong and we return null so the reactive path
/// handles any eventual 403 rather than scheduling a timer at a bad time.
DateTime? flussonicTokenExpiry(String token) {
  final parts = token.split('-');
  if (parts.length < 2) return null;
  final seconds = int.tryParse(parts[parts.length - 2]);
  if (seconds == null) return null;
  final expiry = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  final now = DateTime.now();
  if (expiry.isBefore(now) ||
      expiry.isAfter(now.add(const Duration(hours: 6)))) {
    return null; // parsed the wrong field; let reactive re-resolve handle it
  }
  return expiry;
}
