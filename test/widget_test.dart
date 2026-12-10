// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:io';

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silvertape/accounts/account_models.dart';
import 'package:silvertape/following/following_screen.dart';
import 'package:silvertape/main.dart';
import 'package:silvertape/theme/silvertape_theme.dart';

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
}
