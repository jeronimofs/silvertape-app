// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:silvertape/accounts/account_models.dart';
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
}
