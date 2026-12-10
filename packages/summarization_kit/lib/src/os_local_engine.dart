// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'output_validator.dart';
import 'summarization_engine.dart';

class OsLlmAvailability {
  const OsLlmAvailability({
    required this.available,
    this.providerName = 'OS Local LLM',
    this.contextTokenBudget = 3396,
  });

  final bool available;
  final String providerName;
  final int contextTokenBudget;
}

class OsLlmException implements Exception {
  const OsLlmException({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  bool get isGuardrailViolation => code == 'guardrail_violation';
  bool get isUnsupportedLocale => code == 'unsupported_locale';
}

/// Platform-channel bridge implemented by iOS/macOS (Foundation Models) and Android (ML Kit GenAI).
abstract interface class OsLocalLlmBridge {
  Future<OsLlmAvailability> checkAvailability(String languageTag);
  Future<String> summarize({
    required String systemPrompt,
    required String userPrompt,
    required String languageTag,
  });
}

/// OS-provided local LLM engine (§6.2).
class OsLocalSummarizationEngine implements SummarizationEngine {
  OsLocalSummarizationEngine({
    required OsLocalLlmBridge bridge,
    this.languageTag = 'pt-BR',
    String providerName = 'OS Local LLM',
    int contextTokenBudget = 3396,
  })  : _bridge = bridge,
        _providerName = providerName,
        _contextTokenBudget = contextTokenBudget;

  final OsLocalLlmBridge _bridge;
  final String languageTag;
  String _providerName;
  int _contextTokenBudget;

  @override
  EngineId get id => EngineId.osLocal;

  @override
  String get displayName => _providerName;

  @override
  int get contextTokenBudget => _contextTokenBudget;

  @override
  Future<void> prepare() async {
    final availability = await _bridge.checkAvailability(languageTag);
    if (!availability.available) {
      throw const OsLlmException(
        code: 'unavailable',
        message: 'OS local LLM is not available on this device.',
      );
    }
    _providerName = availability.providerName;
    _contextTokenBudget = availability.contextTokenBudget;
  }

  @override
  Future<ClusterSummaryResult> summarize(ClusterRequest request) async {
    try {
      final raw = await _bridge.summarize(
        systemPrompt: request.systemPrompt,
        userPrompt: request.userPrompt,
        languageTag: languageTag,
      );
      final cleaned = OutputValidator().validate(raw, request.userPrompt) ?? '';
      return ClusterSummaryResult(text: cleaned);
    } on OsLlmException catch (e) {
      if (e.isGuardrailViolation) {
        return const ClusterSummaryResult(
          text: '',
          blockedByGuardrail: true,
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> unload() async {}
}
