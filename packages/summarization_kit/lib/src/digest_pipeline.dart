// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';

import 'map_reduce_summarizer.dart';
import 'prompt_builder.dart';
import 'summarization_engine.dart';

class DigestItem {
  const DigestItem({
    required this.id,
    required this.accountKey,
    required this.summaryText,
    required this.authorLabels,
    required this.statusIds,
    required this.newestPostAt,
    required this.oldestPostAt,
    required this.createdAt,
    required this.engineId,
    this.contentWarning,
  });

  final String id;
  final String accountKey;
  final String summaryText;
  final List<String> authorLabels;
  final List<String> statusIds;
  final DateTime newestPostAt;
  final DateTime oldestPostAt;
  final DateTime createdAt;
  final EngineId engineId;
  final String? contentWarning;
}

class DigestRunProgress {
  const DigestRunProgress({
    required this.stageLabel,
    this.completedClusters = 0,
    this.totalClusters = 0,
  });

  final String stageLabel;
  final int completedClusters;
  final int totalClusters;

  double? get fraction =>
      totalClusters > 0 ? completedClusters / totalClusters : null;
}

class DigestCancellationToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

/// Abstract data source implemented in the app layer (keeps `summarization_kit` free of networking imports, §6.1).
abstract interface class DigestDataSource {
  Future<List<FediverseAccount>> loadFollowing(AccountContext context);
  Future<Set<String>> loadMutedAndBlockedIds(
    AccountContext context,
    List<String> targetAccountIds,
  );
  Future<List<FediverseStatus>> fetchAccountStatuses(
    AccountContext context,
    String targetAccountId, {
    String? minId,
    required DateTime cutoff,
    required bool includeBoosts,
    required int maxPosts,
  });
}

/// Abstract local persistence for digest items and per-followed-account markers (§7.7).
abstract interface class DigestStorage {
  Future<String?> getLastSeenStatusId(
    String localAccountKey,
    String followedAccountId,
  );
  Future<void> setLastSeenStatusId(
    String localAccountKey,
    String followedAccountId,
    String statusId,
    DateTime checkedAt,
  );
  Future<void> saveDigestItem(DigestItem item);
  Future<List<DigestItem>> loadDigestItems(String localAccountKey);
  Future<void> clearDigestItems(String localAccountKey);
}

class DigestPipelineConfig {
  const DigestPipelineConfig({
    this.initialWindow = const Duration(hours: 24),
    this.includeBoosts = false,
    this.maxPostsPerAccount = 100,
    this.maxPostsPerRun = 1000,
    this.includeSpoilerBody = false,
    this.language = 'Portuguese (Brazil)',
  });

  final Duration initialWindow;
  final bool includeBoosts;
  final int maxPostsPerAccount;
  final int maxPostsPerRun;
  final bool includeSpoilerBody;
  final String language;
}

class DigestRunResult {
  const DigestRunResult({
    required this.items,
    required this.followedCount,
    required this.eligibleCount,
    required this.excludedCount,
    required this.cancelled,
  });

  final List<DigestItem> items;
  final int followedCount;
  final int eligibleCount;
  final int excludedCount;
  final bool cancelled;
}

/// Executes the strict 8-step on-device digest pipeline (§7).
class DigestPipeline {
  const DigestPipeline({
    required this.dataSource,
    required this.storage,
    required this.optOutMatcher,
    required this.engine,
    this.clusterBuilder = const ClusterBuilder(),
  });

  final DigestDataSource dataSource;
  final DigestStorage storage;
  final OptOutMatcher optOutMatcher;
  final SummarizationEngine engine;
  final ClusterBuilder clusterBuilder;

  Future<DigestRunResult> run(
    AccountContext context, {
    DigestPipelineConfig config = const DigestPipelineConfig(),
    Set<String> manualExcludedIds = const {},
    DigestCancellationToken? cancellation,
    void Function(DigestRunProgress progress)? onProgress,
    void Function(DigestItem item)? onItemProduced,
  }) async {
    onProgress?.call(
      const DigestRunProgress(stageLabel: 'Carregando perfis seguidos…'),
    );

    // Step 1: Load followed accounts.
    final followed = await dataSource.loadFollowing(context);

    // Step 2: Evaluate AI opt-out on each profile (fail closed).
    final passedOptOut = <FediverseAccount>[];
    for (final account in followed) {
      if (optOutMatcher.evaluateAccount(account).eligible) {
        passedOptOut.add(account);
      }
    }

    // Step 3: Drop muted/blocked/moved/suspended and manual exclusions.
    final candidateIds = passedOptOut
        .where(
          (a) =>
              !a.moved &&
              !a.suspended &&
              !manualExcludedIds.contains(a.id),
        )
        .map((a) => a.id)
        .toList(growable: false);

    final mutedOrBlocked = candidateIds.isEmpty
        ? const <String>{}
        : await dataSource.loadMutedAndBlockedIds(context, candidateIds);

    final eligibleAccounts = passedOptOut
        .where(
          (a) =>
              !a.moved &&
              !a.suspended &&
              !manualExcludedIds.contains(a.id) &&
              !mutedOrBlocked.contains(a.id),
        )
        .toList(growable: false);

    // Step 4: Fetch NEW posts ONLY for eligible accounts.
    final now = DateTime.now().toUtc();
    final cutoff = now.subtract(config.initialWindow);
    final rawStatuses = <FediverseStatus>[];

    for (var i = 0; i < eligibleAccounts.length; i++) {
      if (cancellation?.isCancelled ?? false) break;
      if (rawStatuses.length >= config.maxPostsPerRun) break;

      final target = eligibleAccounts[i];
      onProgress?.call(
        DigestRunProgress(
          stageLabel:
              'Verificando ${i + 1} de ${eligibleAccounts.length} contas…',
        ),
      );

      final lastSeen = await storage.getLastSeenStatusId(
        context.accountKey,
        target.id,
      );

      final fetched = await dataSource.fetchAccountStatuses(
        context,
        target.id,
        minId: lastSeen,
        cutoff: cutoff,
        includeBoosts: config.includeBoosts,
        maxPosts: config.maxPostsPerAccount,
      );

      rawStatuses.addAll(fetched);
    }

    // Step 5: Filter posts + defence-in-depth opt-out re-check.
    final seenKeys = <String>{};
    final eligibleStatuses = <FediverseStatus>[];

    for (final status in rawStatuses) {
      final effective =
          (config.includeBoosts && status.reblog != null) ? status.reblog! : status;

      if (effective.visibility == 'direct') continue;
      if (effective.createdAt.isBefore(cutoff)) continue;
      if (effective.filtered.any(
        (f) => f.filterAction == 'hide' || f.filterAction == 'warn',
      )) {
        continue;
      }

      // Re-run OptOutMatcher on the status's embedded author (and boosted author).
      if (!optOutMatcher.evaluateAccount(status.account).eligible) continue;
      if (!optOutMatcher.evaluateAccount(effective.account).eligible) continue;

      final dedupeKey = '${effective.uri}::${effective.id}';
      if (!seenKeys.add(dedupeKey)) continue;

      eligibleStatuses.add(effective);
    }

    // Step 6: Deterministic clustering.
    final clusters = clusterBuilder.build(eligibleStatuses);
    if (clusters.isEmpty) {
      return DigestRunResult(
        items: const [],
        followedCount: followed.length,
        eligibleCount: eligibleAccounts.length,
        excludedCount: followed.length - eligibleAccounts.length,
        cancelled: cancellation?.isCancelled ?? false,
      );
    }

    // Step 7 & 8: Summarize on-device + persist + advance markers only on completion.
    final summarizer = MapReduceSummarizer(
      promptBuilder: PromptBuilder(
        language: config.language,
        includeSpoilerBody: config.includeSpoilerBody,
      ),
    );

    final produced = <DigestItem>[];
    await engine.prepare();
    try {
      for (var i = 0; i < clusters.length; i++) {
        if (cancellation?.isCancelled ?? false) break;

        final cluster = clusters[i];
        onProgress?.call(
          DigestRunProgress(
            stageLabel: 'Resumindo bloco ${i + 1} de ${clusters.length}…',
            completedClusters: i,
            totalClusters: clusters.length,
          ),
        );

        final summary = await summarizer.summarizeCluster(engine, cluster);
        final authors = <String>{
          for (final s in cluster.statuses)
            s.account.displayName.isNotEmpty
                ? s.account.displayName
                : s.account.username,
        }.toList(growable: false);

        final cw = cluster.statuses
            .map((s) => s.spoilerText.trim())
            .firstWhere((s) => s.isNotEmpty, orElse: () => '');

        final item = DigestItem(
          id: '${context.accountKey}::${cluster.id}::${now.millisecondsSinceEpoch}',
          accountKey: context.accountKey,
          summaryText: summary,
          authorLabels: authors,
          statusIds: cluster.statusIds,
          newestPostAt: cluster.newestAt,
          oldestPostAt: cluster.statuses.first.createdAt,
          createdAt: DateTime.now().toUtc(),
          engineId: engine.id,
          contentWarning: cw.isEmpty ? null : cw,
        );

        await storage.saveDigestItem(item);

        // Advance lastSeenStatusID per followed author only for completed clusters.
        for (final s in cluster.statuses) {
          await storage.setLastSeenStatusId(
            context.accountKey,
            s.account.id,
            s.id,
            now,
          );
        }

        produced.add(item);
        onItemProduced?.call(item);
      }
    } finally {
      await engine.unload();
    }

    return DigestRunResult(
      items: produced,
      followedCount: followed.length,
      eligibleCount: eligibleAccounts.length,
      excludedCount: followed.length - eligibleAccounts.length,
      cancelled: cancellation?.isCancelled ?? false,
    );
  }
}
