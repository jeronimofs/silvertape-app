// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:convert';

import 'package:fediverse_kit/fediverse_kit.dart';

import 'html_content_converter.dart';

class OptOutPatternRule {
  OptOutPatternRule({
    required this.id,
    required this.lang,
    required String regex,
    required this.configurable,
  }) : pattern = RegExp(regex, unicode: true);

  final String id;
  final String lang;
  final RegExp pattern;
  final bool configurable;
}

class OptOutEvaluation {
  const OptOutEvaluation({
    required this.eligible,
    this.ruleId,
    this.matchedText,
    this.reason,
  });

  final bool eligible;
  final String? ruleId;
  final String? matchedText;
  final String? reason;
}

/// Deterministic, fail-closed AI opt-out matcher (§7.2).
class OptOutMatcher {
  OptOutMatcher({
    required List<OptOutPatternRule> rules,
    this.enableConfigurableBotRules = true,
  }) : _rules = rules;

  final List<OptOutPatternRule> _rules;
  final bool enableConfigurableBotRules;

  factory OptOutMatcher.fromPatternsJson(
    String jsonSource, {
    bool enableConfigurableBotRules = true,
  }) {
    final decoded = jsonDecode(jsonSource) as Map<String, dynamic>;
    final rawPatterns = decoded['patterns'] as List<Object?>? ?? const [];
    final rules = <OptOutPatternRule>[];
    for (final entry in rawPatterns) {
      if (entry is! Map<String, dynamic>) continue;
      final id = entry['id'] as String?;
      final lang = entry['lang'] as String? ?? 'und';
      final regex = entry['regex'] as String?;
      final configurable = entry['configurable'] as bool? ?? false;
      if (id != null && regex != null) {
        rules.add(
          OptOutPatternRule(
            id: id,
            lang: lang,
            regex: regex,
            configurable: configurable,
          ),
        );
      }
    }
    return OptOutMatcher(
      rules: rules,
      enableConfigurableBotRules: enableConfigurableBotRules,
    );
  }

  /// Evaluates a [FediverseAccount] profile.
  ///
  /// Fails closed: if `note` is null (partially-loaded account), the account is
  /// treated as excluded.
  OptOutEvaluation evaluateAccount(FediverseAccount account) {
    try {
      if (account.note == null) {
        return const OptOutEvaluation(
          eligible: false,
          ruleId: 'fail-closed-missing-note',
          reason: 'Perfil incompleto (bio ausente); excluído por segurança.',
        );
      }

      final candidates = <String>[
        account.displayName,
        account.username,
        account.acct,
        HtmlContentConverter.toPlainText(account.note!),
        for (final field in account.fields) ...[
          HtmlContentConverter.toPlainText(field.name),
          HtmlContentConverter.toPlainText(field.value),
        ],
      ];

      for (final raw in candidates) {
        final match = evaluateText(raw);
        if (!match.eligible) return match;
      }

      return const OptOutEvaluation(eligible: true);
    } catch (_) {
      return const OptOutEvaluation(
        eligible: false,
        ruleId: 'fail-closed-error',
        reason: 'Erro ao avaliar perfil; excluído por segurança.',
      );
    }
  }

  /// Evaluates a single raw string against the loaded [OptOutPatternRule]s.
  OptOutEvaluation evaluateText(String rawText) {
    final normalized = normalizeForMatching(rawText);
    if (normalized.isEmpty) {
      return const OptOutEvaluation(eligible: true);
    }

    for (final rule in _rules) {
      if (rule.configurable && !enableConfigurableBotRules) continue;
      final m = rule.pattern.firstMatch(normalized);
      if (m != null) {
        final excerpt = m.group(0)?.trim() ?? '';
        return OptOutEvaluation(
          eligible: false,
          ruleId: rule.id,
          matchedText: excerpt,
          reason: 'Perfil indica opt-out de IA (${rule.id}: "$excerpt")',
        );
      }
    }

    return const OptOutEvaluation(eligible: true);
  }

  /// Pipeline: HTML->text, full-width folding, strip diacritics, lowercase,
  /// strip apostrophes, punctuation->space, collapse whitespace.
  static String normalizeForMatching(String input) {
    final plain = HtmlContentConverter.toPlainText(input);
    final sb = StringBuffer();
    for (final rune in plain.runes) {
      // Fold full-width ASCII variants (FF01..FF5E -> 0021..007E).
      final folded = (rune >= 0xFF01 && rune <= 0xFF5E) ? rune - 0xFEE0 : rune;
      // Fold ideographic space (3000) to ASCII space.
      final spaceFolded = folded == 0x3000 ? 0x20 : folded;
      // Strip Unicode combining diacritical marks.
      if (spaceFolded >= 0x0300 && spaceFolded <= 0x036F) continue;
      final ch = String.fromCharCode(spaceFolded).toLowerCase();
      sb.write(_stripLatinDiacritic(ch));
    }

    var text = sb.toString();
    // Strip apostrophes (including curly apostrophes) before punctuation->space
    // so "don't" -> "dont" and "d'ia" -> "d ia" / "dia" handled by patterns.
    text = text.replaceAll(RegExp(r"['’＇]"), '');
    // Replace remaining ASCII/Unicode punctuation with spaces while preserving
    // letters/digits from all scripts (Latin, CJK, etc.).
    text = text.replaceAll(
      RegExp(r'[^\p{L}\p{N}\s]', unicode: true),
      ' ',
    );
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _stripLatinDiacritic(String ch) {
    const map = <String, String>{
      'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a',
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
      'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o',
      'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
      'ç': 'c', 'ñ': 'n', 'ý': 'y', 'ÿ': 'y',
    };
    return map[ch] ?? ch;
  }
}
