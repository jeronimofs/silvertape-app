// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';

import 'output_validator.dart';
import 'prompt_builder.dart';
import 'summarization_engine.dart';

/// Summarizes a cluster, using map-reduce if its posts exceed [SummarizationEngine.contextTokenBudget] (§6.6).
class MapReduceSummarizer {
  const MapReduceSummarizer({
    this.promptBuilder = const PromptBuilder(),
    this.validator = const OutputValidator(),
  });

  final PromptBuilder promptBuilder;
  final OutputValidator validator;

  static const String unavailableFallback =
      'Não foi possível resumir este bloco; toque para ler os posts originais.';

  Future<String> summarizeCluster(
    SummarizationEngine engine,
    DigestCluster cluster,
  ) async {
    final budget = engine.contextTokenBudget;
    final fullPrompt = promptBuilder.buildUserPrompt(cluster.statuses);
    if (TokenBudget.estimateTokens(fullPrompt) <= budget) {
      return _summarizeWithRetry(engine, cluster.id, fullPrompt);
    }

    // Split into ordered chunks at post boundaries.
    final chunks = <List<FediverseStatus>>[];
    var currentChunk = <FediverseStatus>[];
    var currentTokens = 16;

    for (final status in cluster.statuses) {
      final block = promptBuilder.formatStatusBlock(currentChunk.length + 1, status);
      final tokens = TokenBudget.estimateTokens(block) + 4;

      if (currentChunk.isNotEmpty && currentTokens + tokens > budget) {
        chunks.add(currentChunk);
        currentChunk = [];
        currentTokens = 16;
      }

      currentChunk.add(status);
      currentTokens += tokens;
    }
    if (currentChunk.isNotEmpty) {
      chunks.add(currentChunk);
    }

    if (chunks.length == 1) {
      // Single post exceeds budget: truncate its tail cleanly.
      final truncated = _truncateToBudget(fullPrompt, budget);
      return _summarizeWithRetry(engine, cluster.id, truncated);
    }

    final partials = <String>[];
    for (var i = 0; i < chunks.length; i++) {
      final chunkPrompt = _truncateToBudget(
        promptBuilder.buildUserPrompt(chunks[i]),
        budget,
      );
      final summary = await _summarizeWithRetry(
        engine,
        '${cluster.id}-chunk-$i',
        chunkPrompt,
      );
      partials.add(summary);
    }

    final reduceInput = _truncateToBudget(
      '<posts>\n${partials.join('\n\n')}\n</posts>',
      budget,
    );
    return _summarizeWithRetry(engine, '${cluster.id}-reduce', reduceInput);
  }

  Future<String> _summarizeWithRetry(
    SummarizationEngine engine,
    String clusterId,
    String userPrompt,
  ) async {
    for (final stricter in [false, true]) {
      final result = await engine.summarize(
        ClusterRequest(
          clusterId: clusterId,
          systemPrompt: promptBuilder.buildSystemPrompt(stricter: stricter),
          userPrompt: userPrompt,
          stricterRetry: stricter,
        ),
      );
      if (result.blockedByGuardrail) {
        return unavailableFallback;
      }
      final valid = validator.validate(result.text, userPrompt);
      if (valid != null) return valid;
    }
    return unavailableFallback;
  }

  String _truncateToBudget(String prompt, int budgetTokens) {
    if (TokenBudget.estimateTokens(prompt) <= budgetTokens) return prompt;
    final approxChars = (budgetTokens * 3).clamp(120, prompt.length);
    return '${prompt.substring(0, approxChars)} [truncated]\n</posts>';
  }
}
