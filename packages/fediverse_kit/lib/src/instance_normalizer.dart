// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

/// Normalises user-entered fediverse instance domains and handles (RFC 3986).
class InstanceNormalizer {
  const InstanceNormalizer._();

  /// Normalises an instance input (such as `@user@mastodon.social`,
  /// `https://Mastodon.Social/`, or `mastodon.social`) into an HTTPS base [Uri]
  /// with no path, query, or fragment.
  ///
  /// Throws [FormatException] if the input is empty, uses an explicit non-HTTPS
  /// scheme (e.g. `http://`), or cannot be parsed into a valid host.
  static Uri normalizeBaseUrl(String rawInput) {
    var trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Instance domain cannot be empty.');
    }

    // Handle `@user@domain` or `user@domain` inputs.
    if (!trimmed.contains('://')) {
      if (trimmed.startsWith('@')) {
        trimmed = trimmed.substring(1);
      }
      final atIndex = trimmed.indexOf('@');
      if (atIndex >= 0) {
        trimmed = trimmed.substring(atIndex + 1);
      }
      trimmed = 'https://$trimmed';
    }

    final parsed = Uri.parse(trimmed);
    if (parsed.scheme.toLowerCase() != 'https') {
      throw FormatException(
        'Only HTTPS instances are supported (got "${parsed.scheme}").',
      );
    }

    final host = parsed.host.trim().toLowerCase();
    if (host.isEmpty || !host.contains('.')) {
      throw FormatException('Invalid instance host: "$rawInput".');
    }

    return Uri(
      scheme: 'https',
      host: host,
      port: parsed.hasPort ? parsed.port : null,
    );
  }

  /// Extracts a normalised `user@domain` acct string for WebFinger queries.
  static String normalizeHandle(String rawHandle) {
    var trimmed = rawHandle.trim();
    if (trimmed.startsWith('@')) {
      trimmed = trimmed.substring(1);
    }
    final parts = trimmed.split('@');
    if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
      throw FormatException('Invalid fediverse handle: "$rawHandle".');
    }
    final user = parts[0];
    final domain = normalizeBaseUrl(parts[1]).host;
    return '$user@$domain';
  }
}
