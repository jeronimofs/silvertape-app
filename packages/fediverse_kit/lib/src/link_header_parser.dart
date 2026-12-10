// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

/// Parsed `Link` header pagination targets (RFC 8288).
class PageLinks {
  const PageLinks({this.next, this.prev});

  final Uri? next;
  final Uri? prev;
}

class LinkHeaderParser {
  const LinkHeaderParser._();

  static final RegExp _entryPattern = RegExp(r'<([^>]+)>\s*;\s*([^,]+)');
  static final RegExp _relPattern = RegExp(r'rel="([^"]+)"');

  /// Extracts `rel="next"` and `rel="prev"` URIs from an HTTP `Link` header.
  static PageLinks parse(String? linkHeader) {
    if (linkHeader == null || linkHeader.trim().isEmpty) {
      return const PageLinks();
    }

    Uri? next;
    Uri? prev;

    for (final match in _entryPattern.allMatches(linkHeader)) {
      final urlStr = match.group(1)?.trim();
      final params = match.group(2) ?? '';
      if (urlStr == null || urlStr.isEmpty) continue;

      final relMatch = _relPattern.firstMatch(params);
      if (relMatch == null) continue;

      final relValues = relMatch.group(1)!.split(RegExp(r'\s+'));
      final uri = Uri.tryParse(urlStr);
      if (uri == null) continue;

      if (relValues.contains('next') && next == null) {
        next = uri;
      }
      if (relValues.contains('prev') && prev == null) {
        prev = uri;
      }
    }

    return PageLinks(next: next, prev: prev);
  }
}
