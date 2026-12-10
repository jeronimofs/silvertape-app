// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

/// Semantic span produced by [HtmlContentConverter].
class TextSpanSegment {
  const TextSpanSegment({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.code = false,
    this.strikethrough = false,
    this.linkUrl,
    this.isMention = false,
    this.isHashtag = false,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool code;
  final bool strikethrough;
  final String? linkUrl;
  final bool isMention;
  final bool isHashtag;
}

class ParsedHtmlContent {
  const ParsedHtmlContent({
    required this.plainText,
    required this.segments,
  });

  final String plainText;
  final List<TextSpanSegment> segments;
}

/// Converts Mastodon's sanitised HTML subset into plain text and rich spans (§2.2).
class HtmlContentConverter {
  const HtmlContentConverter._();

  static final RegExp _tagOrText = RegExp(r'(<[^>]+>|[^<]+)');
  static final RegExp _attrHref = RegExp(r'''href\s*=\s*["']([^"']+)["']''', caseSensitive: false);
  static final RegExp _attrClass = RegExp(r'''class\s*=\s*["']([^"']+)["']''', caseSensitive: false);
  static final RegExp _numericEntity = RegExp(r'&#(x[0-9a-fA-F]+|\d+);');

  /// Extracts plain text (with paragraph/line breaks) for LLM input and opt-out checks.
  static String toPlainText(String html) => parse(html).plainText;

  /// Parses [html] into both [ParsedHtmlContent.plainText] and [ParsedHtmlContent.segments].
  static ParsedHtmlContent parse(String html) {
    if (html.isEmpty) {
      return const ParsedHtmlContent(plainText: '', segments: []);
    }

    final segments = <TextSpanSegment>[];
    final plain = StringBuffer();

    var boldDepth = 0;
    var italicDepth = 0;
    var codeDepth = 0;
    var strikeDepth = 0;
    var invisibleDepth = 0;
    var ellipsisDepth = 0;
    String? activeLinkUrl;
    var activeIsMention = false;
    var activeIsHashtag = false;
    var needParagraphBreak = false;

    void appendText(String text, {bool isBreak = false}) {
      if (text.isEmpty) return;
      if (needParagraphBreak && !isBreak) {
        if (plain.isNotEmpty) {
          plain.write('\n\n');
          segments.add(const TextSpanSegment(text: '\n\n'));
        }
        needParagraphBreak = false;
      }
      plain.write(text);
      segments.add(
        TextSpanSegment(
          text: text,
          bold: boldDepth > 0,
          italic: italicDepth > 0,
          code: codeDepth > 0,
          strikethrough: strikeDepth > 0,
          linkUrl: activeLinkUrl,
          isMention: activeIsMention,
          isHashtag: activeIsHashtag,
        ),
      );
    }

    for (final match in _tagOrText.allMatches(html)) {
      final token = match.group(0)!;
      if (!token.startsWith('<')) {
        if (invisibleDepth == 0) {
          appendText(decodeEntities(token));
        }
        continue;
      }

      final lower = token.toLowerCase();
      final isClosing = lower.startsWith('</');
      final tagMatch = RegExp(r'^</?\s*([a-z0-9]+)').firstMatch(lower);
      final tag = tagMatch?.group(1) ?? '';

      if (tag == 'br') {
        needParagraphBreak = false;
        appendText('\n', isBreak: true);
        continue;
      }

      if (tag == 'p' || tag == 'blockquote' || tag == 'pre') {
        if (isClosing) {
          if (tag == 'pre' && codeDepth > 0) codeDepth--;
          needParagraphBreak = true;
        } else {
          if (tag == 'pre') codeDepth++;
          if (plain.isNotEmpty) needParagraphBreak = true;
        }
        continue;
      }

      if (tag == 'li') {
        if (!isClosing) {
          if (plain.isNotEmpty && !plain.toString().endsWith('\n')) {
            appendText('\n', isBreak: true);
          }
          needParagraphBreak = false;
          appendText('• ', isBreak: true);
        } else {
          needParagraphBreak = true;
        }
        continue;
      }

      if (tag == 'strong' || tag == 'b') {
        boldDepth = isClosing ? (boldDepth > 0 ? boldDepth - 1 : 0) : boldDepth + 1;
        continue;
      }
      if (tag == 'em' || tag == 'i') {
        italicDepth =
            isClosing ? (italicDepth > 0 ? italicDepth - 1 : 0) : italicDepth + 1;
        continue;
      }
      if (tag == 'code') {
        codeDepth = isClosing ? (codeDepth > 0 ? codeDepth - 1 : 0) : codeDepth + 1;
        continue;
      }
      if (tag == 'del' || tag == 's') {
        strikeDepth =
            isClosing ? (strikeDepth > 0 ? strikeDepth - 1 : 0) : strikeDepth + 1;
        continue;
      }

      if (tag == 'span') {
        if (isClosing) {
          if (ellipsisDepth > 0) {
            ellipsisDepth--;
            appendText('…', isBreak: true);
          }
          if (invisibleDepth > 0) invisibleDepth--;
        } else {
          final classes = _attrClass.firstMatch(token)?.group(1)?.toLowerCase() ?? '';
          final classList = classes.split(RegExp(r'\s+'));
          if (classList.contains('invisible')) {
            invisibleDepth++;
          } else if (classList.contains('ellipsis')) {
            ellipsisDepth++;
          }
        }
        continue;
      }

      if (tag == 'a') {
        if (isClosing) {
          activeLinkUrl = null;
          activeIsMention = false;
          activeIsHashtag = false;
        } else {
          activeLinkUrl = decodeEntities(_attrHref.firstMatch(token)?.group(1) ?? '');
          final classes = _attrClass.firstMatch(token)?.group(1)?.toLowerCase() ?? '';
          final classList = classes.split(RegExp(r'\s+'));
          activeIsMention = classList.contains('mention');
          activeIsHashtag = classList.contains('hashtag');
        }
      }
    }

    return ParsedHtmlContent(
      plainText: plain.toString().trim(),
      segments: segments,
    );
  }

  static String decodeEntities(String input) {
    if (!input.contains('&')) return input;
    var out = input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');

    out = out.replaceAllMapped(_numericEntity, (m) {
      final raw = m.group(1)!;
      final codePoint = raw.startsWith('x') || raw.startsWith('X')
          ? int.tryParse(raw.substring(1), radix: 16)
          : int.tryParse(raw);
      if (codePoint == null || codePoint <= 0 || codePoint > 0x10FFFF) {
        return m.group(0)!;
      }
      return String.fromCharCode(codePoint);
    });
    return out;
  }
}
