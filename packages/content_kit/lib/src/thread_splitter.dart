// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:characters/characters.dart';

/// Splits long texts into Mastodon-compliant thread parts (§10).
class ThreadSplitter {
  const ThreadSplitter({
    this.maxCharacters = 500,
    this.charactersReservedPerUrl = 23,
    this.safetyMargin = 0,
    this.numberParts = true,
  });

  final int maxCharacters;
  final int charactersReservedPerUrl;
  final int safetyMargin;
  final bool numberParts;

  static final RegExp _urlPattern = RegExp(r'https?://[^\s<]+', caseSensitive: false);
  static final RegExp _remoteMentionPattern = RegExp(r'(@[A-Za-z0-9_]+)@[A-Za-z0-9.-]+');

  /// Computes the effective character count as Mastodon counts it.
  int countMastodonCharacters(String text) {
    var transformed = text.replaceAllMapped(_urlPattern, (_) {
      return 'x' * charactersReservedPerUrl;
    });
    transformed = transformed.replaceAllMapped(_remoteMentionPattern, (m) {
      return m.group(1)!;
    });
    return transformed.characters.length;
  }

  /// Splits [rawText] into ordered thread parts, each `<= maxCharacters - safetyMargin`.
  List<String> split(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return const [];

    final effectiveLimit = maxCharacters - safetyMargin;
    if (effectiveLimit <= 10) {
      throw StateError('Effective character limit too small: $effectiveLimit');
    }

    if (countMastodonCharacters(trimmed) <= effectiveLimit) {
      return [trimmed];
    }

    if (!numberParts) {
      return _splitWithBudget(trimmed, (_) => effectiveLimit);
    }

    var estimatedTotal = 2;
    List<String> parts = const [];
    for (var pass = 0; pass < 8; pass++) {
      final totalDigits = estimatedTotal.toString().length;
      parts = _splitWithBudget(trimmed, (partIndex) {
        final suffix = ' (${partIndex + 1}/$estimatedTotal)';
        final reserved = suffix.characters.length +
            (estimatedTotal < 10 ? 1 : totalDigits);
        return (effectiveLimit - reserved).clamp(1, effectiveLimit);
      });
      if (parts.length == estimatedTotal) break;
      estimatedTotal = parts.length;
    }

    final total = parts.length;
    return [
      for (var i = 0; i < total; i++) '${parts[i]} (${i + 1}/$total)',
    ];
  }

  List<String> _splitWithBudget(
    String text,
    int Function(int partIndex) budgetForPart,
  ) {
    final paragraphs = text.split(RegExp(r'\n\s*\n'));
    final result = <String>[];
    final current = StringBuffer();

    void flush() {
      final s = current.toString().trim();
      if (s.isNotEmpty) {
        result.add(s);
      }
      current.clear();
    }

    int currentBudget() => budgetForPart(result.length);

    bool fits(String candidate) =>
        countMastodonCharacters(candidate) <= currentBudget();

    for (final rawPara in paragraphs) {
      final para = rawPara.trim();
      if (para.isEmpty) continue;

      final joinedPara = current.isEmpty ? para : '${current.toString()}\n\n$para';
      if (fits(joinedPara)) {
        current
          ..clear()
          ..write(joinedPara);
        continue;
      }

      if (current.isNotEmpty) {
        flush();
      }

      if (fits(para)) {
        current.write(para);
        continue;
      }

      // Split paragraph by sentences.
      final sentences = _splitSentences(para);
      for (final sentence in sentences) {
        final joinedSentence =
            current.isEmpty ? sentence : '${current.toString()} $sentence';
        if (fits(joinedSentence)) {
          current
            ..clear()
            ..write(joinedSentence);
          continue;
        }
        if (current.isNotEmpty) {
          flush();
        }
        if (fits(sentence)) {
          current.write(sentence);
          continue;
        }

        // Split sentence by words (preserving URLs, mentions, hashtags, :emoji:).
        final words = sentence.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
        for (final word in words) {
          final joinedWord =
              current.isEmpty ? word : '${current.toString()} $word';
          if (fits(joinedWord)) {
            current
              ..clear()
              ..write(joinedWord);
            continue;
          }
          if (current.isNotEmpty) {
            flush();
          }
          if (fits(word)) {
            current.write(word);
            continue;
          }

          // Last resort: split single overlong non-atomic token by grapheme cluster.
          if (_isAtomicToken(word)) {
            result.add(word);
          } else {
            for (final chunk in _splitByGrapheme(word, currentBudget)) {
              result.add(chunk);
            }
          }
        }
      }
    }

    flush();
    return result;
  }

  List<String> _splitSentences(String text) {
    final matches = RegExp(r'[^.!?…]+(?:[.!?…]+|$)').allMatches(text);
    final out = <String>[];
    for (final m in matches) {
      final s = m.group(0)?.trim() ?? '';
      if (s.isNotEmpty) out.add(s);
    }
    return out.isEmpty ? [text] : out;
  }

  bool _isAtomicToken(String token) {
    return _urlPattern.hasMatch(token) ||
        token.startsWith('@') ||
        token.startsWith('#') ||
        (token.startsWith(':') && token.endsWith(':') && token.length > 2);
  }

  List<String> _splitByGrapheme(
    String token,
    int Function() budgetForNext,
  ) {
    final out = <String>[];
    final buf = StringBuffer();
    final budget = budgetForNext();
    for (final g in token.characters) {
      final next = '${buf.toString()}$g';
      if (countMastodonCharacters(next) > budget && buf.isNotEmpty) {
        out.add(buf.toString());
        buf
          ..clear()
          ..write(g);
      } else {
        buf.write(g);
      }
    }
    if (buf.isNotEmpty) {
      out.add(buf.toString());
    }
    return out;
  }
}
