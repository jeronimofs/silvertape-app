// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'accounts/account_models.dart';
import 'accounts/oauth_coordinator.dart';
import 'shell/silvertape_shell.dart';
import 'theme/silvertape_theme.dart';

void main() {
  runApp(const SilverTapeApp());
}

/// Root widget for the unified cross-platform SilverTape application.
class SilverTapeApp extends StatefulWidget {
  const SilverTapeApp({
    super.key,
    this.accountStore,
    this.initialThemeMode = ThemeMode.system,
    this.enableOnboardingGate = true,
  });

  final AccountStore? accountStore;
  final ThemeMode initialThemeMode;
  final bool enableOnboardingGate;

  @override
  State<SilverTapeApp> createState() => _SilverTapeAppState();
}

class _SilverTapeAppState extends State<SilverTapeApp> {
  late final AccountStore _accountStore;
  late ThemeMode _themeMode;
  bool _accountsLoaded = false;

  @override
  void initState() {
    super.initState();
    if (widget.accountStore != null) {
      _accountStore = widget.accountStore!;
      _accountsLoaded = true;
    } else {
      final home = Platform.environment['HOME'];
      final appDir = (home != null &&
              home.isNotEmpty &&
              (Platform.isIOS || Platform.isMacOS))
          ? '$home/Library/Application Support/silvertape'
          : '${Directory.systemTemp.path}/silvertape';
      _accountStore = AccountStore(
        tokenVault: PlatformTokenVault(),
        accountsFile: File('$appDir/accounts.json'),
      );
      _accountStore.loadSaved().whenComplete(() {
        if (mounted) setState(() => _accountsLoaded = true);
      });
    }
    _themeMode = widget.initialThemeMode;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SilverTape',
      debugShowCheckedModeBanner: false,
      theme: SilverTapeTheme.light(),
      darkTheme: SilverTapeTheme.dark(),
      themeMode: _themeMode,
      home: !_accountsLoaded
          ? const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            )
          : SilverTapeShell(
              accountStore: _accountStore,
              themeMode: _themeMode,
              onThemeModeChanged: (mode) => setState(() => _themeMode = mode),
              enableOnboardingGate: widget.enableOnboardingGate,
            ),
    );
  }
}
