// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:flutter/services.dart';
import 'package:summarization_kit/summarization_kit.dart';

/// Flutter [MethodChannel] bridge to OS-provided local LLM engines (§6.2).
class PlatformOsLlmBridge implements OsLocalLlmBridge {
  static const MethodChannel _channel = MethodChannel(
    'br.dev.jeronimo.silvertape/os_llm',
  );

  @override
  Future<OsLlmAvailability> checkAvailability(String languageTag) async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'checkAvailability',
        <String, Object?>{'languageTag': languageTag},
      );
      if (result == null) {
        return const OsLlmAvailability(available: false);
      }
      return OsLlmAvailability(
        available: result['available'] == true,
        providerName: result['providerName'] as String? ?? 'OS Local LLM',
        contextTokenBudget: result['contextTokenBudget'] as int? ?? 3396,
      );
    } on MissingPluginException {
      return const OsLlmAvailability(available: false);
    } on PlatformException {
      return const OsLlmAvailability(available: false);
    }
  }

  @override
  Future<String> summarize({
    required String systemPrompt,
    required String userPrompt,
    required String languageTag,
  }) async {
    try {
      final result = await _channel.invokeMethod<String>(
        'summarize',
        <String, Object?>{
          'systemPrompt': systemPrompt,
          'userPrompt': userPrompt,
          'languageTag': languageTag,
        },
      );
      return result ?? '';
    } on PlatformException catch (e) {
      throw OsLlmException(
        code: e.code,
        message: e.message ?? 'OS LLM invocation failed.',
      );
    }
  }
}
