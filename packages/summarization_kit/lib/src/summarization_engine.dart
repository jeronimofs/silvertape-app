// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

enum EngineId { osLocal, llamaCpp, mock }

class ClusterRequest {
  const ClusterRequest({
    required this.clusterId,
    required this.systemPrompt,
    required this.userPrompt,
    this.stricterRetry = false,
  });

  final String clusterId;
  final String systemPrompt;
  final String userPrompt;
  final bool stricterRetry;
}

class ClusterSummaryResult {
  const ClusterSummaryResult({
    required this.text,
    this.blockedByGuardrail = false,
  });

  final String text;
  final bool blockedByGuardrail;
}

/// On-device summarization engine interface (§6.1).
abstract interface class SummarizationEngine {
  EngineId get id;
  String get displayName;
  int get contextTokenBudget;
  Future<void> prepare();
  Future<ClusterSummaryResult> summarize(ClusterRequest request);
  Future<void> unload();
}

/// Deterministic mock engine for UI development, tests, and CI (§4, §14).
class MockSummarizationEngine implements SummarizationEngine {
  MockSummarizationEngine({
    this.contextTokenBudget = 3396,
    this.cannedResponses = const {},
  });

  final Map<String, ClusterSummaryResult> cannedResponses;
  final List<ClusterRequest> recordedRequests = [];
  bool prepared = false;
  bool unloaded = false;

  @override
  EngineId get id => EngineId.mock;

  @override
  String get displayName => 'Mock (On-device)';

  @override
  final int contextTokenBudget;

  @override
  Future<void> prepare() async {
    prepared = true;
    unloaded = false;
  }

  @override
  Future<ClusterSummaryResult> summarize(ClusterRequest request) async {
    recordedRequests.add(request);
    final canned = cannedResponses[request.clusterId];
    if (canned != null) return canned;

    // Extract first meaningful post line to build a deterministic summary.
    final lines = request.userPrompt
        .split('\n')
        .map((l) => l.trim())
        .where(
          (l) =>
              l.isNotEmpty &&
              l != '<posts>' &&
              l != '</posts>' &&
              !l.startsWith('['),
        )
        .toList(growable: false);

    final snippet = lines.isEmpty ? 'Sem conteúdo textual.' : lines.first;
    final clipped =
        snippet.length > 140 ? '${snippet.substring(0, 140)}…' : snippet;
    return ClusterSummaryResult(text: 'Resumo local: $clipped');
  }

  @override
  Future<void> unload() async {
    unloaded = true;
    prepared = false;
  }
}
