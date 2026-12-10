// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'os_local_engine.dart';
import 'summarization_engine.dart';

enum EnginePreference { auto, forceLlamaCpp }

class EngineSelection {
  const EngineSelection({
    this.engine,
    this.unavailableReason,
  });

  final SummarizationEngine? engine;
  final String? unavailableReason;

  bool get isReady => engine != null;
}

/// Selects between OS-provided local LLM and self-hosted `llama.cpp` + Qwen (§6.1).
class EngineSelector {
  const EngineSelector({
    this.minimumRamBytes = 5690831667, // ~5.3 GiB reported floor (§4)
  });

  final int minimumRamBytes;

  Future<EngineSelection> select({
    required int? physicalMemoryBytes,
    required EnginePreference preference,
    required String languageTag,
    OsLocalLlmBridge? osBridge,
    required bool llamaModelReady,
    required SummarizationEngine llamaEngine,
  }) async {
    if (physicalMemoryBytes != null && physicalMemoryBytes < minimumRamBytes) {
      return const EngineSelection(
        unavailableReason:
            'Memória RAM abaixo do mínimo (6 GB) para sumarização local. O cliente fediverso continua funcionando normalmente.',
      );
    }

    if (preference == EnginePreference.auto && osBridge != null) {
      final availability = await osBridge.checkAvailability(languageTag);
      if (availability.available) {
        return EngineSelection(
          engine: OsLocalSummarizationEngine(
            bridge: osBridge,
            languageTag: languageTag,
            providerName: availability.providerName,
            contextTokenBudget: availability.contextTokenBudget,
          ),
        );
      }
    }

    if (llamaModelReady) {
      return EngineSelection(engine: llamaEngine);
    }

    return const EngineSelection(
      unavailableReason:
          'Baixe o modelo Qwen3-1.7B nos Ajustes para ativar os resumos no dispositivo.',
    );
  }
}
