// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:convert';
import 'dart:io';

import 'package:content_kit/content_kit.dart';
import 'package:crypto/crypto.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silvertape/accounts/account_models.dart';
import 'package:silvertape/accounts/oauth_coordinator.dart';
import 'package:silvertape/compose/compose_screen.dart';
import 'package:silvertape/digest/digest_screen.dart';
import 'package:silvertape/digest/digest_store.dart';
import 'package:silvertape/following/following_screen.dart';
import 'package:silvertape/l10n/app_strings.dart';
import 'package:silvertape/main.dart';
import 'package:silvertape/model/model_store.dart';
import 'package:silvertape/settings/acknowledgements_screen.dart';
import 'package:silvertape/theme/silvertape_theme.dart';
import 'package:silvertape/thread/thread_screen.dart';
import 'package:summarization_kit/summarization_kit.dart';

class _FakeOAuthLauncher implements OAuthSessionLauncher {
  @override
  Future<Uri> authenticate({
    required Uri authUrl,
    required String callbackScheme,
  }) async {
    final state = authUrl.queryParameters['state'] ?? '';
    return Uri.parse('$callbackScheme://oauth?code=auth_code_1&state=$state');
  }
}

void main() {
  testWidgets('renders unified light and dark themes and switches tabs', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = AccountStore(tokenVault: InMemoryTokenVault());
    await tester.pumpWidget(
      SilverTapeApp(
        accountStore: store,
        initialThemeMode: ThemeMode.light,
        enableOnboardingGate: false,
      ),
    );

    expect(find.text('Bem-vindo ao SilverTape'), findsOneWidget);
    expect(find.text('Digest'), findsWidgets);
    expect(find.text('Seguindo'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('APARÊNCIA (INTERFACE UNIFICADA)'), findsOneWidget);

    // Switch to dark theme and verify Scaffold background updates to Obsidian.
    await tester.tap(find.text('Escuro'));
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.backgroundColor, SilverTapeColors.dark.background);
  });

  testWidgets('uses persistent sidebar rail on wide desktop/tablet viewports', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final store = AccountStore(tokenVault: InMemoryTokenVault());
    await tester.pumpWidget(
      SilverTapeApp(accountStore: store, enableOnboardingGate: false),
    );

    expect(find.text('IA 100% no dispositivo'), findsOneWidget);
    expect(find.text('Qwen3-1.7B · llama.cpp'), findsOneWidget);
  });

  test('AccountStore manages multiple accounts and 401 relogin state', () async {
    final vault = InMemoryTokenVault();
    final store = AccountStore(tokenVault: vault);

    const acc1 = StoredAccount(
      serverHost: 'mastodon.social',
      accountId: '1',
      handle: 'alice@mastodon.social',
      displayName: 'Alice',
    );
    const acc2 = StoredAccount(
      serverHost: 'bolha.one',
      accountId: '2',
      handle: 'alice@bolha.one',
      displayName: 'Alice Bolha',
    );

    await store.addAccount(acc1, 'tok1');
    await store.addAccount(acc2, 'tok2');
    expect(store.accounts.length, 2);
    expect(store.activeAccount?.accountKey, acc2.accountKey);

    store.selectAccount(acc1.accountKey);
    final ctx1 = await store.activeContext();
    expect(ctx1?.accessToken, 'tok1');

    store.markNeedsRelogin(acc1.accountKey);
    expect(store.activeAccount?.needsRelogin, isTrue);
    expect(await store.activeContext(), isNull);

    await store.removeAccount(acc1.accountKey);
    expect(await vault.readToken(acc1.accountKey), isNull);
    expect(store.activeAccount?.accountKey, acc2.accountKey);
  });

  testWidgets('FollowingScreen highlights opted-out accounts in red with block icon', (
    tester,
  ) async {
    final matcher = OptOutMatcher.fromPatternsJson(
      File('shared/OptOutPatterns.json').readAsStringSync(),
    );
    const accounts = [
      FediverseAccount(
        id: '1',
        username: 'marina',
        acct: 'marina@bolha.one',
        displayName: 'Marina',
        note: '<p>Dev</p>',
      ),
      FediverseAccount(
        id: '2',
        username: 'grafite',
        acct: 'grafite@mastodon.art',
        displayName: 'Estúdio Grafite',
        note: '<p>Ilustração #NoAI</p>',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: SilverTapeTheme.light(),
        home: Scaffold(
          body: FollowingScreen(accounts: accounts, matcher: matcher),
        ),
      ),
    );

    expect(find.text('Seguindo (2)'), findsOneWidget);
    expect(find.text('1 excluídos'), findsOneWidget);
    expect(find.text('Opt-out IA'), findsOneWidget);
    expect(find.byIcon(Icons.block_outlined), findsWidgets);

    final optedOutName = tester.widget<Text>(find.text('Estúdio Grafite'));
    expect(optedOutName.style?.color, SilverTapeColors.light.danger);

    // Filter to "Não resumidos" only.
    await tester.tap(find.text('Não resumidos'));
    await tester.pumpAndSettle();
    expect(find.text('Estúdio Grafite'), findsOneWidget);
    expect(find.text('Marina'), findsNothing);
  });

  testWidgets('DigestScreen displays summary items and AI disclosure', (
    tester,
  ) async {
    final accountStore = AccountStore(tokenVault: InMemoryTokenVault());
    await accountStore.addAccount(
      const StoredAccount(
        serverHost: 'bolha.one',
        accountId: '1',
        handle: 'jeronimo@bolha.one',
        displayName: 'Jerônimo',
      ),
      'tok',
    );

    final storage = InMemoryDigestStorage();
    await storage.saveDigestItem(
      DigestItem(
        id: 'd1',
        accountKey: 'bolha.one::1',
        summaryText: 'Marina compartilhou melhorias de latência no PostgreSQL.',
        authorLabels: const ['Marina Costa'],
        statusIds: const ['s1', 's2'],
        newestPostAt: DateTime.utc(2026, 12, 10, 9, 42),
        oldestPostAt: DateTime.utc(2026, 12, 10, 9, 14),
        createdAt: DateTime.utc(2026, 12, 10, 10, 0),
        engineId: EngineId.mock,
      ),
    );

    final controller = DigestController(
      dataSource: FediverseDigestDataSource(MastodonApiBackend()),
      storage: storage,
      selectEngine: () async =>
          EngineSelection(engine: MockSummarizationEngine()),
    );
    await controller.loadForAccount('bolha.one::1');

    await tester.pumpWidget(
      MaterialApp(
        theme: SilverTapeTheme.light(),
        home: Scaffold(
          body: DigestScreen(
            accountStore: accountStore,
            digestController: controller,
            onRefresh: () async {},
            onOpenSettings: () {},
          ),
        ),
      ),
    );

    expect(find.text('Marina Costa'), findsOneWidget);
    expect(find.text('2 posts'), findsOneWidget);
    expect(
      find.text('Marina compartilhou melhorias de latência no PostgreSQL.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Resumos gerados localmente no seu dispositivo por IA'),
      findsOneWidget,
    );
  });

  test('ModelStore downloads, verifies SHA-256, rejects bad hash, and deletes', () async {
    final tempDir = await Directory.systemTemp.createTemp('st_model_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final payload = 'fake-gguf-weights'.codeUnits;
    final expectedSha = sha256.convert(payload).toString();

    final okClient = MockClient.streaming((request, bodyStream) async {
      return http.StreamedResponse(
        Stream<List<int>>.value(payload),
        200,
        contentLength: payload.length,
      );
    });

    final goodStore = ModelStore(
      storageDirectory: tempDir,
      catalogEntry: ModelCatalogEntry(
        id: 'Qwen/Qwen3-1.7B',
        displayName: 'Qwen3-1.7B',
        filename: 'test.gguf',
        downloadUrl: Uri.parse('https://example.org/test.gguf'),
        expectedBytes: payload.length,
        expectedSha256: expectedSha,
        license: 'Apache-2.0',
      ),
      httpClient: okClient,
    );

    await goodStore.downloadModel();
    expect(goodStore.status, ModelDownloadStatus.ready);
    expect(await goodStore.modelFile.exists(), isTrue);

    await goodStore.deleteModel();
    expect(goodStore.status, ModelDownloadStatus.notDownloaded);
    expect(await goodStore.modelFile.exists(), isFalse);

    final badStore = ModelStore(
      storageDirectory: tempDir,
      catalogEntry: ModelCatalogEntry(
        id: 'Qwen/Qwen3-1.7B',
        displayName: 'Qwen3-1.7B',
        filename: 'bad.gguf',
        downloadUrl: Uri.parse('https://example.org/bad.gguf'),
        expectedBytes: payload.length,
        expectedSha256: '0000000000000000000000000000000000000000000000000000000000000000',
        license: 'Apache-2.0',
      ),
      httpClient: okClient,
    );

    await badStore.downloadModel();
    expect(badStore.status, ModelDownloadStatus.failed);
    expect(await badStore.modelFile.exists(), isFalse);
  });

  testWidgets('ComposeScreen previews multi-part thread split', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SilverTapeTheme.light(),
        home: const Scaffold(
          body: ComposeScreen(maxCharacters: 60),
        ),
      ),
    );

    await tester.enterText(
      find.byType(TextField).last,
      'Primeira frase longa para dividir a thread automaticamente. '
      'Segunda frase longa garantindo duas ou mais partes no compositor.',
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('PRÉVIA ('), findsOneWidget);
    expect(find.textContaining('Parte 1/'), findsOneWidget);
  });

  test('ResumableThreadSender resumes from failed part without duplicating sent parts', () async {
    final sentKeys = <String>[];
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == 2) {
        return http.Response('{"error":"temporary"}', 503);
      }
      sentKeys.add(request.headers['Idempotency-Key'] ?? '');
      return http.Response(
        jsonEncode({
          'id': 'status-$calls',
          'uri': 'https://example.social/s/$calls',
          'created_at': '2026-12-10T12:00:00Z',
          'content': '<p>part</p>',
          'account': {'id': '1', 'username': 'me', 'acct': 'me'},
        }),
        200,
      );
    });

    final sender = ResumableThreadSender(
      backend: MastodonApiBackend(httpClient: client),
      context: AccountContext(
        serverBaseUrl: Uri.parse('https://example.social'),
        accountId: '1',
        accessToken: 'tok',
      ),
      parts: const ['Part 1', 'Part 2'],
      visibility: 'public',
      batchId: 'batch-1',
    );

    await expectLater(sender.sendRemaining(), throwsException);
    expect(sender.sentCount, 1);
    expect(sentKeys, ['batch-1-part-0']);

    await sender.sendRemaining();
    expect(sender.isComplete, isTrue);
    expect(sentKeys, ['batch-1-part-0', 'batch-1-part-1']);
  });

  testWidgets('ThreadScreen, AcknowledgementsScreen, and AppStrings work', (
    tester,
  ) async {
    const author = FediverseAccount(
      id: '1',
      username: 'marina',
      acct: 'marina@bolha.one',
      displayName: 'Marina',
      note: '<p>Dev</p>',
    );
    final status = FediverseStatus(
      id: 's1',
      uri: 'u1',
      createdAt: DateTime.utc(2026, 12, 10, 9, 14),
      account: author,
      spoilerText: 'Alerta',
      content: '<p>Conteúdo oculto</p>',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: SilverTapeTheme.light(),
        home: ThreadScreen(
          title: 'Marina',
          statusIds: const ['s1'],
          initialStatuses: [status],
        ),
      ),
    );
    expect(find.text('CW: Alerta'), findsOneWidget);
    expect(find.text('Conteúdo oculto'), findsNothing);
    await tester.tap(find.text('Mostrar'));
    await tester.pumpAndSettle();
    expect(find.text('Conteúdo oculto'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: SilverTapeTheme.dark(),
        home: const AcknowledgementsScreen(),
      ),
    );
    expect(find.textContaining('Data Not Collected'), findsOneWidget);
    expect(find.text('llama.cpp (tag b5092)'), findsOneWidget);

    expect(const AppStrings(isPortuguese: false).followingTab, 'Following');
    expect(const AppStrings(isPortuguese: true).followingTab, 'Seguindo');
  });

  test('OAuthCoordinator completes full PKCE login and verifies credentials', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/.well-known/oauth-authorization-server') {
        return http.Response('Not found', 404);
      }
      if (request.url.path == '/api/v1/apps') {
        return http.Response(
          jsonEncode({'client_id': 'cid', 'client_secret': 'csec'}),
          200,
        );
      }
      if (request.url.path == '/oauth/token') {
        return http.Response(
          jsonEncode({'access_token': 'real_tok_123', 'token_type': 'Bearer'}),
          200,
        );
      }
      if (request.url.path == '/api/v1/accounts/verify_credentials') {
        return http.Response(
          jsonEncode({
            'id': '42',
            'username': 'jeronimo',
            'acct': 'jeronimo',
            'display_name': 'Jerônimo',
          }),
          200,
        );
      }
      if (request.url.path == '/api/v2/instance') {
        return http.Response(
          jsonEncode({
            'domain': 'bolha.us',
            'title': 'Bolha',
            'configuration': {
              'statuses': {'max_characters': 500},
            },
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final coordinator = OAuthCoordinator(
      backend: MastodonApiBackend(httpClient: client),
      launcher: _FakeOAuthLauncher(),
    );

    final result = await coordinator.login('bolha.us');
    expect(result.accessToken, 'real_tok_123');
    expect(result.account.serverHost, 'bolha.us');
    expect(result.account.handle, 'jeronimo@bolha.us');
    expect(result.account.displayName, 'Jerônimo');
  });
}
