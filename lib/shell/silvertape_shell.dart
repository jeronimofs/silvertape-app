// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../accounts/account_models.dart';
import '../following/following_screen.dart';
import '../theme/silvertape_theme.dart';
import '../widgets/silvertape_ui.dart';

enum SilverTapeDestination {
  digest(label: 'Digest', icon: Icons.auto_awesome_outlined),
  following(label: 'Seguindo', icon: Icons.group_outlined),
  explore(label: 'Explorar', icon: Icons.search_rounded),
  compose(label: 'Postar', icon: Icons.edit_outlined),
  settings(label: 'Ajustes', icon: Icons.tune_rounded);

  const SilverTapeDestination({
    required this.label,
    required this.icon,
  });

  final String label;
  final IconData icon;
}

/// Unified responsive application shell across mobile, tablet, and desktop (§8).
class SilverTapeShell extends StatefulWidget {
  const SilverTapeShell({
    super.key,
    required this.accountStore,
    required this.themeMode,
    required this.onThemeModeChanged,
    this.followedAccounts = const [],
    this.optOutMatcher,
  });

  final AccountStore accountStore;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final List<FediverseAccount> followedAccounts;
  final OptOutMatcher? optOutMatcher;

  @override
  State<SilverTapeShell> createState() => _SilverTapeShellState();
}

class _SilverTapeShellState extends State<SilverTapeShell> {
  SilverTapeDestination _current = SilverTapeDestination.digest;
  OptOutMatcher? _loadedMatcher;
  final Set<String> _manualExcludedIds = {};

  @override
  void initState() {
    super.initState();
    if (widget.optOutMatcher != null) {
      _loadedMatcher = widget.optOutMatcher;
    } else {
      _loadPatterns();
    }
  }

  Future<void> _loadPatterns() async {
    try {
      final jsonStr = await rootBundle.loadString('shared/OptOutPatterns.json');
      if (mounted) {
        setState(() {
          _loadedMatcher = OptOutMatcher.fromPatternsJson(jsonStr);
        });
      }
    } catch (_) {
      // Keeps matcher null until loaded; fails closed if needed.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return ListenableBuilder(
      listenable: widget.accountStore,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide =
                constraints.maxWidth >= SilverTapeTheme.mobileBreakpoint;

            final body = Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: SilverTapeTheme.maxReadingWidth,
                ),
                child: _buildBody(context),
              ),
            );

            if (isWide) {
              return Scaffold(
                backgroundColor: colors.background,
                body: SafeArea(
                  child: Row(
                    children: [
                      _SidebarRail(
                        current: _current,
                        onSelect: (d) => setState(() => _current = d),
                      ),
                      Expanded(child: body),
                    ],
                  ),
                ),
              );
            }

            return Scaffold(
              backgroundColor: colors.background,
              body: SafeArea(bottom: false, child: body),
              bottomNavigationBar: _BottomBar(
                current: _current,
                onSelect: (d) => setState(() => _current = d),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBody(BuildContext context) {
    final active = widget.accountStore.activeAccount;

    return switch (_current) {
      SilverTapeDestination.digest => _DigestPlaceholderView(
          activeAccount: active,
          accountStore: widget.accountStore,
          onOpenSettings: () =>
              setState(() => _current = SilverTapeDestination.settings),
        ),
      SilverTapeDestination.following => FollowingScreen(
          accounts: widget.followedAccounts,
          matcher: _loadedMatcher ?? OptOutMatcher(rules: const []),
          manualExcludedIds: _manualExcludedIds,
          onToggleManualExclude: (id) => setState(() {
            if (!_manualExcludedIds.remove(id)) {
              _manualExcludedIds.add(id);
            }
          }),
        ),
      SilverTapeDestination.explore => const Column(
          children: [
            SilverTapeHeader(title: 'Explorar & Notificações'),
            Expanded(
              child: SilverTapeEmptyState(
                icon: Icons.search_rounded,
                title: 'Busca e notificações',
                message:
                    'Resolva URLs remotas pelo seu servidor e acompanhe menções, impulsos e favoritos.',
              ),
            ),
          ],
        ),
      SilverTapeDestination.compose => const Column(
          children: [
            SilverTapeHeader(title: 'Novo post (Thread longa)'),
            Expanded(
              child: SilverTapeEmptyState(
                icon: Icons.edit_outlined,
                title: 'Compositor de threads',
                message:
                    'Escreva textos longos com divisão automática, contagem fiel ao servidor e retomada segura.',
              ),
            ),
          ],
        ),
      SilverTapeDestination.settings => _SettingsView(
          accountStore: widget.accountStore,
          themeMode: widget.themeMode,
          onThemeModeChanged: widget.onThemeModeChanged,
        ),
    };
  }
}

class _SidebarRail extends StatelessWidget {
  const _SidebarRail({
    required this.current,
    required this.onSelect,
  });

  final SilverTapeDestination current;
  final ValueChanged<SilverTapeDestination> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Container(
      width: 220,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(right: BorderSide(color: colors.border)),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'ST',
                    style: TextStyle(
                      color: colors.accentForeground,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'SilverTape',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final dest in SilverTapeDestination.values) ...[
            _RailItem(
              destination: dest,
              selected: dest == current,
              onTap: () => onSelect(dest),
            ),
            const SizedBox(height: 4),
          ],
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'IA 100% no dispositivo',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Qwen3-1.7B · llama.cpp',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final SilverTapeDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SilverTapeTheme.controlRadius),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? colors.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(SilverTapeTheme.controlRadius),
        ),
        child: Row(
          children: [
            Icon(
              destination.icon,
              size: 18,
              color: selected ? colors.accent : colors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                destination.label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? colors.accent : colors.textSecondary,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.current,
    required this.onSelect,
  });

  final SilverTapeDestination current;
  final ValueChanged<SilverTapeDestination> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (final dest in SilverTapeDestination.values)
              Expanded(
                child: InkWell(
                  onTap: () => onSelect(dest),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          dest.icon,
                          size: 20,
                          color: dest == current
                              ? colors.accent
                              : colors.textSecondary,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          dest.label,
                          style: TextStyle(
                            color: dest == current
                                ? colors.accent
                                : colors.textSecondary,
                            fontSize: 11,
                            fontWeight: dest == current
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DigestPlaceholderView extends StatelessWidget {
  const _DigestPlaceholderView({
    required this.activeAccount,
    required this.accountStore,
    required this.onOpenSettings,
  });

  final StoredAccount? activeAccount;
  final AccountStore accountStore;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final trailing = activeAccount == null
        ? const SilverTapePill(
            label: 'Sem conta',
            tone: SilverTapePillTone.neutral,
          )
        : PopupMenuButton<String>(
            onSelected: accountStore.selectAccount,
            itemBuilder: (context) => [
              for (final acc in accountStore.accounts)
                PopupMenuItem<String>(
                  value: acc.accountKey,
                  child: Text('@${acc.handle}'),
                ),
            ],
            child: SilverTapePill(
              label: '@${activeAccount!.handle}',
              tone: activeAccount!.needsRelogin
                  ? SilverTapePillTone.danger
                  : SilverTapePillTone.accent,
            ),
          );

    return Column(
      children: [
        SilverTapeHeader(title: 'Digest', trailing: trailing),
        Expanded(
          child: activeAccount == null
              ? SilverTapeEmptyState(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Bem-vindo ao SilverTape',
                  message:
                      'Adicione uma conta Mastodon ou compatível nos Ajustes para gerar resumos locais do que você segue.',
                  actionLabel: 'Ir para Ajustes',
                  onAction: onOpenSettings,
                )
              : activeAccount!.needsRelogin
                  ? SilverTapeEmptyState(
                      icon: Icons.lock_reset_outlined,
                      title: 'Sessão expirada (401)',
                      message:
                          'A conta @${activeAccount!.handle} precisa autenticar novamente para continuar.',
                      actionLabel: 'Gerenciar contas',
                      onAction: onOpenSettings,
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const SilverTapePill(
                              label: 'On-device · Qwen3-1.7B',
                              tone: SilverTapePillTone.accent,
                            ),
                            FilledButton.icon(
                              onPressed: null,
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Atualizar'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SilverTapeCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Conta ativa: @${activeAccount!.handle}',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'O pipeline de digest e o motor local de sumarização serão conectados nas Fases 4–6.',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Resumos gerados localmente no seu dispositivo por IA e podem conter erros. Toque em um item para ler os posts originais.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 11,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
        ),
      ],
    );
  }
}

class _SettingsView extends StatelessWidget {
  const _SettingsView({
    required this.accountStore,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final AccountStore accountStore;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Column(
      children: [
        const SilverTapeHeader(title: 'Ajustes'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'APARÊNCIA (INTERFACE UNIFICADA)',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 8),
              SilverTapeCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    for (final entry in <(ThemeMode, String)>[
                      (ThemeMode.system, 'Sistema'),
                      (ThemeMode.light, 'Claro'),
                      (ThemeMode.dark, 'Escuro'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: InkWell(
                            onTap: () => onThemeModeChanged(entry.$1),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: themeMode == entry.$1
                                    ? colors.accentSoft
                                    : colors.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                entry.$2,
                                style: TextStyle(
                                  color: themeMode == entry.$1
                                      ? colors.accent
                                      : colors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'CONTAS CONECTADAS',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 8),
              SilverTapeCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (accountStore.accounts.isEmpty)
                      Text(
                        'Nenhuma conta adicionada ainda.',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13,
                        ),
                      )
                    else
                      for (final acc in accountStore.accounts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      acc.displayName,
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      '@${acc.handle}',
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (acc.needsRelogin)
                                const SilverTapePill(
                                  label: 'Re-login',
                                  tone: SilverTapePillTone.danger,
                                )
                              else if (accountStore.activeAccount?.accountKey ==
                                  acc.accountKey)
                                const SilverTapePill(
                                  label: 'Ativa',
                                  tone: SilverTapePillTone.success,
                                ),
                              IconButton(
                                tooltip: 'Remover conta',
                                onPressed: () =>
                                    accountStore.removeAccount(acc.accountKey),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: colors.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 6),
                    FilledButton.icon(
                      onPressed: () => _showDemoLoginDialog(context),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                      label: const Text('Adicionar conta (OAuth + PKCE)'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showDemoLoginDialog(BuildContext context) async {
    final controller = TextEditingController(text: 'mastodon.social');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Conectar instância'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Servidor do fediverso',
            hintText: 'ex: mastodon.social',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Conectar'),
          ),
        ],
      ),
    );
    if (confirmed == true && controller.text.trim().isNotEmpty) {
      final host = controller.text
          .trim()
          .replaceFirst(RegExp(r'^https?://'), '')
          .split('/')
          .first
          .toLowerCase();
      await accountStore.addAccount(
        StoredAccount(
          serverHost: host,
          accountId: 'preview-1',
          handle: 'usuario@$host',
          displayName: 'Conta Preview',
        ),
        'preview-token',
      );
    }
    controller.dispose();
  }
}
