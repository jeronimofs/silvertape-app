// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:summarization_kit/summarization_kit.dart';

class HomeTimelineWindow {
  const HomeTimelineWindow({
    required this.statuses,
    required this.hasMore,
    this.oldestSeenId,
    this.newestSeenId,
  });

  final List<FediverseStatus> statuses;
  final bool hasMore;
  final String? oldestSeenId;
  final String? newestSeenId;
}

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

  Future<HomeTimelineWindow> fetchHomeTimelineWindow(
    AccountContext context, {
    required DateTime cutoff,
    String? maxId,
    String? sinceId,
    int maxPosts = 400,
  }) async {
    final collected = <FediverseStatus>[];
    Uri? nextUrl;
    var currentMaxId = maxId;
    var currentSinceId = sinceId;
    var hasMore = false;
    String? oldestSeenId;
    String? newestSeenId;

    while (collected.length < maxPosts) {
      final page = await backend.fetchHomeTimeline(
        context,
        pageUrl: nextUrl,
        maxId: nextUrl == null ? currentMaxId : null,
        sinceId: nextUrl == null ? currentSinceId : null,
      );
      if (page.items.isEmpty) {
        hasMore = false;
        break;
      }

      var hitCutoff = false;
      for (final status in page.items) {
        newestSeenId ??= status.id;
        if (status.createdAt.toUtc().isBefore(cutoff)) {
          hitCutoff = true;
          break;
        }
        oldestSeenId = status.id;
        collected.add(status);
        if (collected.length >= maxPosts) break;
      }

      if (hitCutoff) {
        hasMore = true;
        break;
      }
      if (page.links.next == null) {
        hasMore = false;
        break;
      }
      hasMore = true;
      nextUrl = page.links.next;
      currentMaxId = null;
      currentSinceId = null;
    }

    return HomeTimelineWindow(
      statuses: collected,
      hasMore: hasMore,
      oldestSeenId: oldestSeenId,
      newestSeenId: newestSeenId,
    );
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

/// A single toot entry under an author card in the 24h Digest.
class DigestTootEntry {
  DigestTootEntry({
    required this.status,
    required this.targetStatus,
    required this.createdAt,
    required this.plainText,
    this.subject,
    this.isSummarizing = true,
  });

  /// The timeline status (may be a retoot).
  final FediverseStatus status;

  /// The original status to summarize and open in the thread view.
  final FediverseStatus targetStatus;

  /// Timestamp of the post in the home timeline.
  final DateTime createdAt;

  /// Pure plain-text content with appended media alt texts.
  final String plainText;

  /// Short subject extracted by the local LLM, or null while pending.
  String? subject;

  /// True while waiting for or running the local LLM on this toot.
  bool isSummarizing;
}

/// An author card in the 24h Digest, ordered with most recent authors first.
class DigestAuthorCard {
  DigestAuthorCard({
    required this.account,
    required this.entries,
  });

  /// Followed account that wrote or retooted the posts.
  final FediverseAccount account;

  /// Toots by/retooted by this author in the last 24h (newest first).
  final List<DigestTootEntry> entries;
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
  bool _isLoadingMore = false;
  bool _hasMoreHistory = false;
  DigestRunProgress? _progress;
  String? _errorMessage;
  List<DigestItem> _items = const [];
  List<DigestAuthorCard> _authorCards = [];
  final Map<String, DigestAuthorCard> _cardsByAccountId = {};
  final Set<String> _seenStatusIds = {};
  final Map<String, bool> _optOutCache = {};
  DateTime? _currentCutoff;
  DateTime? _lastUpdatedAt;
  String? _oldestTimelineStatusId;
  String? _newestTimelineStatusId;
  AccountContext? _lastContext;
  OptOutMatcher? _lastMatcher;
  Set<String> _lastManualExcludedIds = const {};
  DigestCancellationToken? _cancellation;
  String? _engineLabel;

  bool get isRunning => _isRunning;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMoreHistory => _hasMoreHistory;
  bool get needsFullRefresh24h =>
      _lastUpdatedAt == null ||
      DateTime.now().toUtc().difference(_lastUpdatedAt!) >
          const Duration(hours: 24);
  DigestRunProgress? get progress => _progress;
  String? get errorMessage => _errorMessage;
  List<DigestItem> get items => _items;
  List<DigestAuthorCard> get authorCards => _authorCards;

  /// Name of the engine used by the last selection, or a neutral label before any run.
  String get engineLabel => _engineLabel ?? 'Modelo local';

  Future<void> loadForAccount(String accountKey) async {
    _items = await storage.loadDigestItems(accountKey);
    notifyListeners();
  }

  bool _isExcluded(
    FediverseAccount account,
    OptOutMatcher matcher,
    Set<String> manualExcludedIds,
  ) {
    if (manualExcludedIds.contains(account.id)) return true;
    return _optOutCache.putIfAbsent(
      account.id,
      () => !matcher.evaluateAccount(account).eligible,
    );
  }

  String _fallbackSubject(String plainText) {
    final firstLine = plainText
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => plainText.trim());
    if (firstLine.length <= 72) return firstLine;
    return '${firstLine.substring(0, 72).trimRight()}…';
  }

  Future<void> runDigest({
    required AccountContext context,
    required OptOutMatcher matcher,
    Set<String> manualExcludedIds = const {},
    DigestPipelineConfig config = const DigestPipelineConfig(),
  }) async {
    if (_isRunning) return;
    final accountChanged = _lastContext?.accountKey != context.accountKey;
    final fullRefresh =
        needsFullRefresh24h || _authorCards.isEmpty || accountChanged;

    _lastContext = context;
    _lastMatcher = matcher;
    _lastManualExcludedIds = manualExcludedIds;

    if (fullRefresh) {
      _authorCards = [];
      _cardsByAccountId.clear();
      _seenStatusIds.clear();
      _oldestTimelineStatusId = null;
      _newestTimelineStatusId = null;
      _hasMoreHistory = false;
      _currentCutoff =
          DateTime.now().toUtc().subtract(const Duration(hours: 24));

      await _runWindow(
        context: context,
        matcher: matcher,
        manualExcludedIds: manualExcludedIds,
        cutoff: _currentCutoff!,
        maxId: null,
        sinceId: null,
        prependNew: false,
        updateLastUpdatedAt: true,
        stageLabel: 'Buscando feed das últimas 24h…',
      );
    } else {
      final sinceCutoff =
          _lastUpdatedAt!.subtract(const Duration(minutes: 1));
      await _runWindow(
        context: context,
        matcher: matcher,
        manualExcludedIds: manualExcludedIds,
        cutoff: sinceCutoff,
        maxId: null,
        sinceId: _newestTimelineStatusId,
        prependNew: true,
        updateLastUpdatedAt: true,
        stageLabel: 'Buscando posts mais recentes…',
      );
    }
  }

  /// Loads the previous 24-hour window and integrates new posts into existing cards.
  Future<void> loadMore24h() async {
    final context = _lastContext;
    final matcher = _lastMatcher;
    final previousCutoff = _currentCutoff;
    if (_isRunning ||
        context == null ||
        matcher == null ||
        previousCutoff == null) {
      return;
    }

    var nextCutoff = previousCutoff.subtract(const Duration(hours: 24));
    _currentCutoff = nextCutoff;
    _isLoadingMore = true;

    try {
      for (var attempt = 0; attempt < 4; attempt++) {
        final added = await _runWindow(
          context: context,
          matcher: matcher,
          manualExcludedIds: _lastManualExcludedIds,
          cutoff: nextCutoff,
          maxId: _oldestTimelineStatusId,
          sinceId: null,
          prependNew: false,
          updateLastUpdatedAt: false,
          stageLabel: 'Carregando mais 24h…',
        );
        if (added > 0 || !_hasMoreHistory || _cancellation?.isCancelled == true) {
          break;
        }
        nextCutoff = nextCutoff.subtract(const Duration(hours: 24));
        _currentCutoff = nextCutoff;
      }
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  Future<int> _runWindow({
    required AccountContext context,
    required OptOutMatcher matcher,
    required Set<String> manualExcludedIds,
    required DateTime cutoff,
    required String? maxId,
    required String? sinceId,
    required bool prependNew,
    required bool updateLastUpdatedAt,
    required String stageLabel,
  }) async {
    _isRunning = true;
    _errorMessage = null;
    _progress = DigestRunProgress(stageLabel: stageLabel);
    final token = DigestCancellationToken();
    _cancellation = token;
    notifyListeners();

    try {
      final selection = await selectEngine();
      final engine = selection.engine;
      _engineLabel = engine?.displayName;

      final HomeTimelineWindow window;
      if (dataSource is FediverseDigestDataSource) {
        window = await (dataSource as FediverseDigestDataSource)
            .fetchHomeTimelineWindow(
          context,
          cutoff: cutoff,
          maxId: maxId,
          sinceId: sinceId,
        );
      } else {
        window = const HomeTimelineWindow(statuses: [], hasMore: false);
      }

      if (token.isCancelled) return 0;

      if (!prependNew) {
        _hasMoreHistory = window.hasMore;
        if (window.oldestSeenId != null) {
          _oldestTimelineStatusId = window.oldestSeenId;
        }
      }
      if (window.newestSeenId != null &&
          (_newestTimelineStatusId == null || prependNew)) {
        _newestTimelineStatusId = window.newestSeenId;
      }
      if (updateLastUpdatedAt) {
        _lastUpdatedAt = DateTime.now().toUtc();
      }

      final newEntries = <DigestTootEntry>[];
      var addedCount = 0;
      // When prepending newer posts, iterate oldest-to-newest so each prepend
      // puts the newest post/author at index 0.
      final orderedStatuses =
          prependNew ? window.statuses.reversed : window.statuses;

      for (final status in orderedStatuses) {
        if (!_seenStatusIds.add(status.id)) continue;

        // 3a. Discard replies to another toot.
        if (status.inReplyToId != null) continue;

        // 3b. Consider original posts and retoots.
        final isRetoot = status.reblog != null;
        final target = status.reblog ?? status;

        // 3c. Check AI opt-out (cached), and for retoots also check original author.
        if (_isExcluded(status.account, matcher, manualExcludedIds)) continue;
        if (isRetoot &&
            _isExcluded(target.account, matcher, manualExcludedIds)) {
          continue;
        }

        // 3e. Plain text only + media alt texts appended at the end.
        final plain = HtmlContentConverter.toPlainText(target.content);
        final altTexts = target.mediaAttachments
            .map((m) => m.description?.trim() ?? '')
            .where((d) => d.isNotEmpty)
            .toList();
        final combinedParts = <String>[
          if (plain.isNotEmpty) plain,
          ...altTexts,
        ];
        final combinedText = combinedParts.join('\n').trim();
        if (combinedText.isEmpty) continue;

        final normalizedSingleLine =
            combinedText.replaceAll(RegExp(r'\s+'), ' ').trim();
        final isShort = normalizedSingleLine.length <= 120;

        final entry = DigestTootEntry(
          status: status,
          targetStatus: target,
          createdAt: status.createdAt,
          plainText: combinedText,
          subject: isShort ? normalizedSingleLine : null,
          isSummarizing: !isShort,
        );

        final existing = _cardsByAccountId[status.account.id];
        if (existing != null) {
          if (prependNew) {
            existing.entries.insert(0, entry);
            _authorCards.remove(existing);
            _authorCards.insert(0, existing);
          } else {
            existing.entries.add(entry);
          }
        } else {
          final created = DigestAuthorCard(
            account: status.account,
            entries: [entry],
          );
          _cardsByAccountId[status.account.id] = created;
          if (prependNew) {
            _authorCards.insert(0, created);
          } else {
            _authorCards.add(created);
          }
        }

        addedCount++;
        if (!isShort) {
          if (prependNew) {
            newEntries.insert(0, entry);
          } else {
            newEntries.add(entry);
          }
        }
      }

      // Draw all author cards immediately with "[dd/MM HH:mm]: Resumindo" placeholders.
      notifyListeners();

      if (newEntries.isEmpty) {
        return addedCount;
      }

      if (engine == null) {
        for (final entry in newEntries) {
          entry.isSummarizing = false;
        }
        _errorMessage = selection.unavailableReason ??
            'Nenhum modelo local disponível para gerar resumos.';
        return addedCount;
      }

      const promptBuilder = PromptBuilder();
      const validator = OutputValidator();

      await engine.prepare();
      try {
        // 5. Extract only the subject for each newly extracted toot, one by one.
        for (var i = 0; i < newEntries.length; i++) {
          if (token.isCancelled) {
            for (var j = i; j < newEntries.length; j++) {
              newEntries[j].isSummarizing = false;
            }
            break;
          }

          final entry = newEntries[i];
          _progress = DigestRunProgress(
            stageLabel: 'Extraindo assunto ${i + 1} de ${newEntries.length}…',
            completedClusters: i,
            totalClusters: newEntries.length,
          );
          notifyListeners();

          try {
            final result = await engine.summarize(
              ClusterRequest(
                clusterId: entry.targetStatus.id,
                systemPrompt: promptBuilder.buildSubjectSystemPrompt(),
                userPrompt:
                    promptBuilder.buildSubjectUserPrompt(entry.plainText),
              ),
            );
            entry.subject = validator.validateSubject(result.text) ??
                _fallbackSubject(entry.plainText);
          } catch (_) {
            entry.subject = _fallbackSubject(entry.plainText);
          } finally {
            entry.isSummarizing = false;
            notifyListeners();
          }
        }
      } finally {
        await engine.unload();
      }
      return addedCount;
    } catch (e) {
      _errorMessage = e.toString();
      return 0;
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
    _authorCards = [];
    _cardsByAccountId.clear();
    _seenStatusIds.clear();
    _oldestTimelineStatusId = null;
    _newestTimelineStatusId = null;
    _lastUpdatedAt = null;
    _hasMoreHistory = false;
    notifyListeners();
  }
}
