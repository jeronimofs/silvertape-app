// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

/// Conservative token estimator for on-device context budgeting (§6.6).
class TokenBudget {
  const TokenBudget({
    this.contextTokenLimit = 4096,
    this.reservedTokens = 700,
  });

  final int contextTokenLimit;
  final int reservedTokens;

  int get usableInputTokens =>
      (contextTokenLimit - reservedTokens).clamp(256, contextTokenLimit);

  /// Estimates tokens using ~1 token per CJK char and ~1 token per 3.5 Latin chars.
  static int estimateTokens(String text) {
    if (text.isEmpty) return 0;
    var cjkCount = 0;
    var otherCount = 0;
    for (final rune in text.runes) {
      if (_isCjk(rune)) {
        cjkCount++;
      } else {
        otherCount++;
      }
    }
    final latinTokens = (otherCount / 3.5).ceil();
    return cjkCount + latinTokens;
  }

  static bool _isCjk(int rune) {
    return (rune >= 0x4E00 && rune <= 0x9FFF) ||
        (rune >= 0x3040 && rune <= 0x30FF) ||
        (rune >= 0xAC00 && rune <= 0xD7AF);
  }
}
