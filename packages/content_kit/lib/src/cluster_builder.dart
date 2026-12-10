// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:fediverse_kit/fediverse_kit.dart';

import 'html_content_converter.dart';
import 'token_budget.dart';

enum ClusterKind { thread, authorBundle }

/// A deterministic group of eligible statuses ready for on-device summarization (§7.6).
class DigestCluster {
  const DigestCluster({
    required this.id,
    required this.kind,
    required this.statuses,
    required this.newestAt,
  });

  final String id;
  final ClusterKind kind;
  final List<FediverseStatus> statuses;
  final DateTime newestAt;

  List<String> get statusIds =>
      statuses.map((s) => s.id).toList(growable: false);
}

/// Groups eligible statuses into thread clusters and author bundles (§7.6).
class ClusterBuilder {
  const ClusterBuilder({this.maxBundleInputTokens = 3000});

  final int maxBundleInputTokens;

  /// Builds clusters ordered newest-first by each cluster's newest post.
  List<DigestCluster> build(List<FediverseStatus> eligibleStatuses) {
    if (eligibleStatuses.isEmpty) return const [];

    final byId = <String, FediverseStatus>{
      for (final s in eligibleStatuses) s.id: s,
    };

    // Build undirected adjacency for connected thread components.
    final adjacency = <String, Set<String>>{
      for (final s in eligibleStatuses) s.id: <String>{},
    };
    for (final s in eligibleStatuses) {
      final parentId = s.inReplyToId;
      if (parentId != null && byId.containsKey(parentId)) {
        adjacency[s.id]!.add(parentId);
        adjacency[parentId]!.add(s.id);
      }
    }

    final visited = <String>{};
    final clusters = <DigestCluster>[];
    final standalone = <FediverseStatus>[];

    for (final s in eligibleStatuses) {
      if (visited.contains(s.id)) continue;
      if (adjacency[s.id]!.isEmpty) {
        visited.add(s.id);
        standalone.add(s);
        continue;
      }

      // BFS to collect connected thread component.
      final component = <FediverseStatus>[];
      final queue = <String>[s.id];
      visited.add(s.id);
      while (queue.isNotEmpty) {
        final curr = queue.removeAt(0);
        component.add(byId[curr]!);
        for (final neighbor in adjacency[curr]!) {
          if (visited.add(neighbor)) {
            queue.add(neighbor);
          }
        }
      }

      component.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      clusters.add(
        DigestCluster(
          id: 'thread-${component.first.id}',
          kind: ClusterKind.thread,
          statuses: component,
          newestAt: component.last.createdAt,
        ),
      );
    }

    // Group remaining standalone statuses by author, split by token budget.
    final byAuthor = <String, List<FediverseStatus>>{};
    for (final s in standalone) {
      byAuthor.putIfAbsent(s.account.id, () => []).add(s);
    }

    for (final entry in byAuthor.entries) {
      final posts = entry.value
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      var currentBundle = <FediverseStatus>[];
      var currentTokens = 0;
      var part = 0;

      for (final post in posts) {
        final plain = HtmlContentConverter.toPlainText(post.content);
        final tokens = TokenBudget.estimateTokens(plain) + 24;
        if (currentBundle.isNotEmpty &&
            currentTokens + tokens > maxBundleInputTokens) {
          clusters.add(
            DigestCluster(
              id: 'author-${entry.key}-$part',
              kind: ClusterKind.authorBundle,
              statuses: currentBundle,
              newestAt: currentBundle.last.createdAt,
            ),
          );
          part++;
          currentBundle = [];
          currentTokens = 0;
        }
        currentBundle.add(post);
        currentTokens += tokens;
      }

      if (currentBundle.isNotEmpty) {
        clusters.add(
          DigestCluster(
            id: 'author-${entry.key}-$part',
            kind: ClusterKind.authorBundle,
            statuses: currentBundle,
            newestAt: currentBundle.last.createdAt,
          ),
        );
      }
    }

    clusters.sort((a, b) => b.newestAt.compareTo(a.newestAt));
    return clusters;
  }
}
