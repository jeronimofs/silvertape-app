// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:material_ui/material_ui.dart';

/// Minimal, zero-dependency en / pt-BR localization (§1, §15).
class AppStrings {
  const AppStrings({required this.isPortuguese});

  final bool isPortuguese;

  static AppStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final lang = locale?.languageCode.toLowerCase() ?? 'pt';
    return AppStrings(isPortuguese: lang != 'en');
  }

  String get digestTab => 'Digest';
  String get followingTab => isPortuguese ? 'Seguindo' : 'Following';
  String get exploreTab => isPortuguese ? 'Explorar' : 'Explore';
  String get composeTab => isPortuguese ? 'Postar' : 'Compose';
  String get settingsTab => isPortuguese ? 'Ajustes' : 'Settings';

  String get aiDisclosure => isPortuguese
      ? 'Resumos gerados localmente no seu dispositivo por IA e podem conter erros. Toque em um item para ler os posts originais.'
      : 'Summaries are generated on your device by an AI and may contain mistakes. Tap an item to read the original posts.';

  String get acknowledgementsTitle =>
      isPortuguese ? 'Privacidade & Reconhecimentos' : 'Privacy & Acknowledgements';
}
