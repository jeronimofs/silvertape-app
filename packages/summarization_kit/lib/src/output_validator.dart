// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

/// Sanitizes and validates model output (§6.3, §6.7).
class OutputValidator {
  const OutputValidator({this.maxOutputLength = 900});

  final int maxOutputLength;

  static final RegExp _thinkBlock = RegExp(
    r'<think>[\s\S]*?</think>',
    caseSensitive: false,
  );

  /// Strips `<think>…</think>` blocks and returns null if output is invalid.
  String? validate(String rawOutput, String inputText) {
    var cleaned = rawOutput.replaceAll(_thinkBlock, '').trim();
    if (cleaned.isEmpty) return null;

    if (cleaned.length > maxOutputLength) {
      cleaned = '${cleaned.substring(0, maxOutputLength).trimRight()}…';
    }

    final normalizedOut = cleaned.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final normalizedIn =
        inputText.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (normalizedOut == normalizedIn) {
      return null;
    }

    return cleaned;
  }

  /// Normalizes a short subject line returned by the LLM.
  String? validateSubject(String rawOutput) {
    var cleaned = rawOutput.replaceAll(_thinkBlock, '').trim();
    if (cleaned.isEmpty) return null;

    // Take only the first non-empty line.
    final lines = cleaned
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return null;
    cleaned = lines.first;

    // Strip common prefixes and wrapping quotes.
    cleaned = cleaned.replaceFirst(
      RegExp(r'^(assunto|tema|tópico|topico|resumo|subject|topic)\s*:\s*',
          caseSensitive: false),
      '',
    );
    cleaned = cleaned.replaceAll(RegExp(r'^["“”\x27]+|["“”\x27]+$'), '').trim();
    cleaned = cleaned.replaceFirst(RegExp(r'\.+$'), '').trim();
    if (cleaned.isEmpty) return null;

    if (cleaned.length > 140) {
      cleaned = '${cleaned.substring(0, 140).trimRight()}…';
    }
    return cleaned;
  }
}
