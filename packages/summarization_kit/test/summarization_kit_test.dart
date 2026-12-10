// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:io';

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:summarization_kit/summarization_kit.dart';
import 'package:test/test.dart';

class _FakeDataSource implements DigestDataSource {
  _FakeDataSource({
    required this.following,
    required this.statusesByAccount,
  });

  final List<FediverseAccount> following;
  final Map<String, List<FediverseStatus>> statusesByAccount;
  final List<String> fetchedAccountIds = [];

  @override
  Future<List<FediverseAccount>> loadFollowing(AccountContext context) async =>
      following;

  @override
  Future<Set<String>> loadMutedAndBlockedIds(
    AccountContext context,
    List<String> targetAccountIds,
  ) async =>
      const {};

  @override
  Future<List<FediverseStatus>> fetchAccountStatuses(
    AccountContext context,
    String targetAccountId, {
    String? minId,
    required DateTime cutoff,
    required bool includeBoosts,
    required int maxPosts,
  }) async {
    fetchedAccountIds.add(targetAccountId);
    return statusesByAccount[targetAccountId] ?? const [];
  }
}

class _InMemoryDigestStorage implements DigestStorage {
  final Map<String, String> markers = {};
  final List<DigestItem> saved = [];

  @override
  Future<String?> getLastSeenStatusId(
    String localAccountKey,
    String followedAccountId,
  ) async =>
      markers['$localAccountKey::$followedAccountId'];

  @override
  Future<void> setLastSeenStatusId(
    String localAccountKey,
    String followedAccountId,
    String statusId,
    DateTime checkedAt,
  ) async {
    markers['$localAccountKey::$followedAccountId'] = statusId;
  }

  @override
  Future<void> saveDigestItem(DigestItem item) async => saved.add(item);

  @override
  Future<List<DigestItem>> loadDigestItems(String localAccountKey) async =>
      saved.where((i) => i.accountKey == localAccountKey).toList();

  @override
  Future<void> clearDigestItems(String localAccountKey) async {
    saved.removeWhere((i) => i.accountKey == localAccountKey);
  }
}

class _StubLlamaRuntime implements LlamaNativeRuntime {
  bool loaded = false;
  bool unloaded = false;

  @override
  Future<void> load(LlamaCppConfig config) async {
    loaded = true;
    unloaded = false;
  }

  @override
  Future<String> generate({
    required String systemPrompt,
    required String userPrompt,
    required int maxTokens,
    required double temperature,
    required int seed,
  }) async {
    return '<think>raciocínio interno</think>Resumo Qwen limpo.';
  }

  @override
  Future<void> unload() async {
    unloaded = true;
    loaded = false;
  }
}

class _FakeOsBridge implements OsLocalLlmBridge {
  _FakeOsBridge({this.available = true, this.throwGuardrail = false});

  final bool available;
  final bool throwGuardrail;

  @override
  Future<OsLlmAvailability> checkAvailability(String languageTag) async {
    return OsLlmAvailability(
      available: available,
      providerName: 'Apple Foundation Models',
    );
  }

  @override
  Future<String> summarize({
    required String systemPrompt,
    required String userPrompt,
    required String languageTag,
  }) async {
    if (throwGuardrail) {
      throw const OsLlmException(
        code: 'guardrail_violation',
        message: 'Blocked',
      );
    }
    return 'Resumo via OS Local LLM.';
  }
}

void main() {
  late OptOutMatcher matcher;

  setUpAll(() {
    matcher = OptOutMatcher.fromPatternsJson(
      File('../../shared/OptOutPatterns.json').readAsStringSync(),
    );
  });

  test('never queries opted-out accounts and drops boosts of opted-out authors', () async {
    final now = DateTime.now().toUtc();
    const eligible = FediverseAccount(
      id: '10',
      username: 'marina',
      acct: 'marina@bolha.one',
      displayName: 'Marina',
      note: '<p>Engenheira de software</p>',
    );
    const optedOut = FediverseAccount(
      id: '20',
      username: 'grafite',
      acct: 'grafite@mastodon.art',
      displayName: 'Grafite',
      note: '<p>No AI please! #NoAI</p>',
    );

    final dataSource = _FakeDataSource(
      following: [eligible, optedOut],
      statusesByAccount: {
        '10': [
          FediverseStatus(
            id: '101',
            uri: 'u101',
            createdAt: now.subtract(const Duration(minutes: 20)),
            account: eligible,
            content: '<p>Migramos o banco para NVMe.</p>',
          ),
          // Boost of optedOut's post: must be dropped!
          FediverseStatus(
            id: '102',
            uri: 'u102',
            createdAt: now.subtract(const Duration(minutes: 10)),
            account: eligible,
            content: '',
            reblog: FediverseStatus(
              id: '202',
              uri: 'u202',
              createdAt: now.subtract(const Duration(minutes: 15)),
              account: optedOut,
              content: '<p>Secret opted-out artwork post</p>',
            ),
          ),
        ],
        '20': [
          FediverseStatus(
            id: '201',
            uri: 'u201',
            createdAt: now.subtract(const Duration(minutes: 5)),
            account: optedOut,
            content: '<p>Must never be fetched</p>',
          ),
        ],
      },
    );

    final engine = MockSummarizationEngine();
    final storage = _InMemoryDigestStorage();
    final pipeline = DigestPipeline(
      dataSource: dataSource,
      storage: storage,
      optOutMatcher: matcher,
      engine: engine,
    );

    final ctx = AccountContext(
      serverBaseUrl: Uri.parse('https://bolha.one'),
      accountId: '1',
      accessToken: 'tok',
    );

    final result = await pipeline.run(
      ctx,
      config: const DigestPipelineConfig(includeBoosts: true),
    );

    expect(dataSource.fetchedAccountIds, ['10']);
    expect(result.followedCount, 2);
    expect(result.eligibleCount, 1);
    expect(result.excludedCount, 1);
    expect(result.items.length, 1);
    expect(engine.unloaded, isTrue);

    final allPrompts = engine.recordedRequests.map((r) => r.userPrompt).join('\n');
    expect(allPrompts, isNot(contains('Must never be fetched')));
    expect(allPrompts, isNot(contains('Secret opted-out artwork post')));
    expect(allPrompts, contains('Migramos o banco para NVMe.'));
    expect(storage.markers['${ctx.accountKey}::10'], '101');
  });

  test('PromptBuilder hides spoiler body by default and OutputValidator strips <think>', () {
    const pb = PromptBuilder();
    const author = FediverseAccount(
      id: '1',
      username: 'rafa',
      acct: 'rafa@ursal.zone',
      displayName: 'Rafael',
      note: '<p>Oi</p>',
    );
    final status = FediverseStatus(
      id: '1',
      uri: 'u1',
      createdAt: DateTime.utc(2026, 12, 10, 22, 0),
      account: author,
      spoilerText: 'Spoilers de Severance',
      content: '<p>Texto secreto do spoiler</p>',
    );

    final userPrompt = pb.buildUserPrompt([status]);
    expect(userPrompt, contains('Content warning: Spoilers de Severance'));
    expect(userPrompt, isNot(contains('Texto secreto do spoiler')));

    const validator = OutputValidator();
    final cleaned = validator.validate(
      '<think>internal reasoning</think>\nResumo limpo.',
      userPrompt,
    );
    expect(cleaned, 'Resumo limpo.');
    expect(validator.validate('   ', userPrompt), isNull);
  });

  test('MapReduceSummarizer splits oversized clusters across chunks', () async {
    final engine = MockSummarizationEngine(contextTokenBudget: 90);
    const author = FediverseAccount(
      id: '1',
      username: 'alice',
      acct: 'alice@example.social',
      displayName: 'Alice',
      note: '<p>Bio</p>',
    );

    final statuses = List.generate(
      4,
      (i) => FediverseStatus(
        id: '${i + 1}',
        uri: 'u$i',
        createdAt: DateTime.utc(2026, 12, 10, 9, i),
        account: author,
        content: '<p>Post $i com texto suficiente para ultrapassar o orçamento pequeno de tokens do teste.</p>',
      ),
    );

    final cluster = DigestCluster(
      id: 'c1',
      kind: ClusterKind.authorBundle,
      statuses: statuses,
      newestAt: statuses.last.createdAt,
    );

    final summary = await const MapReduceSummarizer().summarizeCluster(
      engine,
      cluster,
    );
    expect(summary, isNotEmpty);
    expect(engine.recordedRequests.length, greaterThan(1));
  });

  test('LlamaCppSummarizationEngine manages lifecycle and strips <think>', () async {
    final runtime = _StubLlamaRuntime();
    final engine = LlamaCppSummarizationEngine(
      config: const LlamaCppConfig(modelPath: '/tmp/model.gguf'),
      runtime: runtime,
    );

    await engine.prepare();
    expect(runtime.loaded, isTrue);

    final out = await engine.summarize(
      const ClusterRequest(
        clusterId: 'c1',
        systemPrompt: 'sys',
        userPrompt: '<posts>\n[1] Alice:\nOlá\n</posts>',
      ),
    );
    expect(out.text, 'Resumo Qwen limpo.');

    await engine.unload();
    expect(runtime.unloaded, isTrue);
  });

  test('EngineSelector picks OS local when available, falls back or blocks below 6 GB', () async {
    const selector = EngineSelector();
    final llama = MockSummarizationEngine();

    // Below 6 GB RAM floor -> unavailableReason
    final lowRam = await selector.select(
      physicalMemoryBytes: 4 * 1024 * 1024 * 1024,
      preference: EnginePreference.auto,
      languageTag: 'pt-BR',
      osBridge: _FakeOsBridge(available: true),
      llamaModelReady: true,
      llamaEngine: llama,
    );
    expect(lowRam.isReady, isFalse);
    expect(lowRam.unavailableReason, isNotNull);

    // Auto with OS available -> OsLocalSummarizationEngine
    final osSelected = await selector.select(
      physicalMemoryBytes: 6 * 1024 * 1024 * 1024,
      preference: EnginePreference.auto,
      languageTag: 'pt-BR',
      osBridge: _FakeOsBridge(available: true),
      llamaModelReady: true,
      llamaEngine: llama,
    );
    expect(osSelected.engine?.id, EngineId.osLocal);

    // Force llama.cpp -> selects llamaEngine
    final forced = await selector.select(
      physicalMemoryBytes: 6 * 1024 * 1024 * 1024,
      preference: EnginePreference.forceLlamaCpp,
      languageTag: 'pt-BR',
      osBridge: _FakeOsBridge(available: true),
      llamaModelReady: true,
      llamaEngine: llama,
    );
    expect(forced.engine, same(llama));

    // Guardrail violation handled cleanly
    final guardrailEngine = OsLocalSummarizationEngine(
      bridge: _FakeOsBridge(throwGuardrail: true),
    );
    final res = await guardrailEngine.summarize(
      const ClusterRequest(clusterId: 'c', systemPrompt: 's', userPrompt: 'u'),
    );
    expect(res.blockedByGuardrail, isTrue);
  });
}
