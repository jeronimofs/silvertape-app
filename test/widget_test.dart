// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:io';

import 'package:content_kit/content_kit.dart';
import 'package:crypto/crypto.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silvertape/accounts/account_models.dart';
import 'package:silvertape/digest/digest_screen.dart';
import 'package:silvertape/digest/digest_store.dart';
import 'package:silvertape/following/following_screen.dart';
import 'package:silvertape/main.dart';
import 'package:silvertape/model/model_store.dart';
import 'package:silvertape/theme/silvertape_theme.dart';
import 'package:summarization_kit/summarization_kit.dart';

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
    await tester.pumpWidget(SilverTapeApp(accountStore: store));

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
      engine: MockSummarizationEngine(),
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
}
