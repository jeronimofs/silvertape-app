// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:summarization_kit/summarization_kit.dart';

/// App-layer [DigestDataSource] backed by [FediverseBackend].
class FediverseDigestDataSource implements DigestDataSource {
  const FediverseDigestDataSource(this.backend);

  final FediverseBackend backend;

  @override
  Future<List<FediverseAccount>> loadFollowing(AccountContext context) async {
    final all = <FediverseAccount>[];
    Uri? nextUrl;
    do {
      final page = await backend.fetchFollowing(context, pageUrl: nextUrl);
      all.addAll(page.items);
      nextUrl = page.links.next;
    } while (nextUrl != null);
    return all;
  }

  @override
  Future<Set<String>> loadMutedAndBlockedIds(
    AccountContext context,
    List<String> targetAccountIds,
  ) async {
    final excluded = <String>{};

    Uri? nextMutes;
    do {
      final page = await backend.fetchMutes(context, pageUrl: nextMutes);
      for (final acc in page.items) {
        excluded.add(acc.id);
      }
      nextMutes = page.links.next;
    } while (nextMutes != null);

    // Check relationships in batches of 40.
    for (var i = 0; i < targetAccountIds.length; i += 40) {
      final end =
          (i + 40 < targetAccountIds.length) ? i + 40 : targetAccountIds.length;
      final batch = targetAccountIds.sublist(i, end);
      final rels = await backend.fetchRelationships(context, batch);
      for (final rel in rels) {
        if (rel.blocking || rel.muting || rel.domainBlocking) {
          excluded.add(rel.id);
        }
      }
    }

    return excluded;
  }

  @override
  Future<List<FediverseStatus>> fetchAccountStatuses(
    AccountContext context,
    String targetAccountId, {
    String? minId,
    required DateTime cutoff,
    required bool includeBoosts,
    required int maxPosts,
  }) async {
    final collected = <FediverseStatus>[];
    Uri? nextUrl;

    while (collected.length < maxPosts) {
      final page = await backend.fetchAccountStatuses(
        context,
        targetAccountId,
        pageUrl: nextUrl,
        minId: nextUrl == null ? minId : null,
        excludeReblogs: !includeBoosts,
      );
      if (page.items.isEmpty) break;

      var hitCutoff = false;
      for (final status in page.items) {
        if (status.createdAt.isBefore(cutoff)) {
          hitCutoff = true;
          break;
        }
        collected.add(status);
        if (collected.length >= maxPosts) break;
      }

      if (hitCutoff || page.links.next == null) break;
      nextUrl = page.links.next;
    }

    return collected;
  }
}

/// Local in-memory [DigestStorage] for Phase 4 (replaced by SQLite/Drift in persistence expansion).
class InMemoryDigestStorage implements DigestStorage {
  final Map<String, String> _markers = {};
  final Map<String, List<DigestItem>> _itemsByAccount = {};

  @override
  Future<String?> getLastSeenStatusId(
    String localAccountKey,
    String followedAccountId,
  ) async =>
      _markers['$localAccountKey::$followedAccountId'];

  @override
  Future<void> setLastSeenStatusId(
    String localAccountKey,
    String followedAccountId,
    String statusId,
    DateTime checkedAt,
  ) async {
    _markers['$localAccountKey::$followedAccountId'] = statusId;
  }

  @override
  Future<void> saveDigestItem(DigestItem item) async {
    final list = _itemsByAccount.putIfAbsent(item.accountKey, () => []);
    list.removeWhere((existing) => existing.id == item.id);
    list.add(item);
    list.sort((a, b) => b.newestPostAt.compareTo(a.newestPostAt));
  }

  @override
  Future<List<DigestItem>> loadDigestItems(String localAccountKey) async {
    return List.unmodifiable(_itemsByAccount[localAccountKey] ?? const []);
  }

  @override
  Future<void> clearDigestItems(String localAccountKey) async {
    _itemsByAccount.remove(localAccountKey);
  }
}

/// Coordinates digest generation, progressive updates, and cancellation.
class DigestController extends ChangeNotifier {
  DigestController({
    required this.dataSource,
    required this.storage,
    required this.selectEngine,
  });

  final DigestDataSource dataSource;
  final DigestStorage storage;

  // Chosen at each run instead of fixed at construction: the best engine depends
  // on the current preference and on whether the model has finished downloading.
  final Future<EngineSelection> Function() selectEngine;

  bool _isRunning = false;
  DigestRunProgress? _progress;
  String? _errorMessage;
  List<DigestItem> _items = const [];
  DigestCancellationToken? _cancellation;
  String? _engineLabel;

  bool get isRunning => _isRunning;
  DigestRunProgress? get progress => _progress;
  String? get errorMessage => _errorMessage;
  List<DigestItem> get items => _items;

  /// Name of the engine used by the last selection, or a neutral label before any run.
  String get engineLabel => _engineLabel ?? 'Modelo local';

  Future<void> loadForAccount(String accountKey) async {
    _items = await storage.loadDigestItems(accountKey);
    notifyListeners();
  }

  Future<void> runDigest({
    required AccountContext context,
    required OptOutMatcher matcher,
    Set<String> manualExcludedIds = const {},
    DigestPipelineConfig config = const DigestPipelineConfig(),
  }) async {
    if (_isRunning) return;
    _isRunning = true;
    _errorMessage = null;
    _progress = const DigestRunProgress(stageLabel: 'Iniciando…');
    final token = DigestCancellationToken();
    _cancellation = token;
    notifyListeners();

    try {
      // Without a real engine there is nothing to summarize: report why instead of
      // producing placeholder text.
      final selection = await selectEngine();
      final engine = selection.engine;
      _engineLabel = engine?.displayName;
      if (engine == null) {
        _errorMessage = selection.unavailableReason ??
            'Nenhum modelo local disponível para gerar resumos.';
        return;
      }

      final pipeline = DigestPipeline(
        dataSource: dataSource,
        storage: storage,
        optOutMatcher: matcher,
        engine: engine,
      );

      await pipeline.run(
        context,
        config: config,
        manualExcludedIds: manualExcludedIds,
        cancellation: token,
        onProgress: (p) {
          _progress = p;
          notifyListeners();
        },
        onItemProduced: (item) async {
          _items = await storage.loadDigestItems(context.accountKey);
          notifyListeners();
        },
      );

      _items = await storage.loadDigestItems(context.accountKey);
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isRunning = false;
      _progress = null;
      _cancellation = null;
      notifyListeners();
    }
  }

  void cancel() {
    _cancellation?.cancel();
  }

  Future<void> clearHistory(String accountKey) async {
    await storage.clearDigestItems(accountKey);
    _items = const [];
    notifyListeners();
  }
}
