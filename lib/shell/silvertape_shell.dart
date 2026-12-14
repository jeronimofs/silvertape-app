// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:io';

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:summarization_kit/summarization_kit.dart';

import '../accounts/account_models.dart';
import '../accounts/oauth_coordinator.dart';
import '../compose/compose_screen.dart';
import '../digest/digest_screen.dart';
import '../digest/digest_store.dart';
import '../explore/explore_screen.dart';
import '../following/following_screen.dart';
import '../llm/platform_os_llm_bridge.dart';
import '../model/model_store.dart';
import '../settings/acknowledgements_screen.dart';
import '../theme/silvertape_theme.dart';
import '../thread/thread_screen.dart';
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
    this.digestController,
    this.modelStore,
    this.enableOnboardingGate = true,
  });

  final AccountStore accountStore;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final List<FediverseAccount> followedAccounts;
  final OptOutMatcher? optOutMatcher;
  final DigestController? digestController;
  final ModelStore? modelStore;
  final bool enableOnboardingGate;

  @override
  State<SilverTapeShell> createState() => _SilverTapeShellState();
}

class _SilverTapeShellState extends State<SilverTapeShell> {
  SilverTapeDestination _current = SilverTapeDestination.digest;
  OptOutMatcher? _loadedMatcher;
  late final DigestController _digestController;
  late final ModelStore _modelStore;
  final FediverseBackend _backend = MastodonApiBackend();
  late final OAuthCoordinator _oauthCoordinator =
      OAuthCoordinator(backend: _backend);
  AccountContext? _activeContext;
  EnginePreference _enginePreference = EnginePreference.auto;
  final Set<String> _manualExcludedIds = {};
  final EngineSelector _engineSelector = const EngineSelector();
  final PlatformOsLlmBridge _osBridge = PlatformOsLlmBridge();
  LlamaCppSummarizationEngine? _llamaEngine;
  String? _autoRefreshedAccountKey;
  bool _checkingCapabilities = true;
  OsLlmAvailability? _osAvailability;
  bool _osPromptAcknowledged = false;
  final TextEditingController _onboardingServerController =
      TextEditingController();
  bool _onboardingLoggingIn = false;
  String? _onboardingLoginError;

  @override
  void initState() {
    super.initState();
    widget.accountStore.addListener(_syncActiveContext);
    _syncActiveContext();
    _digestController = widget.digestController ??
        DigestController(
          dataSource: FediverseDigestDataSource(MastodonApiBackend()),
          storage: InMemoryDigestStorage(),
          selectEngine: _selectEngine,
        );
    final home = Platform.environment['HOME'];
    final baseDir = (home != null && home.isNotEmpty && (Platform.isIOS || Platform.isMacOS))
        ? '$home/Library/Application Support/silvertape_models'
        : '${Directory.systemTemp.path}/silvertape_models';
    _modelStore = widget.modelStore ??
        ModelStore(
          storageDirectory: Directory(baseDir),
        );
    _initCapabilities();
    if (widget.optOutMatcher != null) {
      _loadedMatcher = widget.optOutMatcher;
    } else {
      _loadPatterns();
    }
  }

  Future<void> _initCapabilities() async {
    await _modelStore.refreshStatus();
    OsLlmAvailability availability;
    try {
      availability = await _osBridge.checkAvailability('pt-BR');
    } catch (_) {
      availability = const OsLlmAvailability(available: false);
    }
    if (!mounted) return;
    setState(() {
      _osAvailability = availability;
      _checkingCapabilities = false;
    });
  }

  @override
  void dispose() {
    widget.accountStore.removeListener(_syncActiveContext);
    _onboardingServerController.dispose();
    // Frees the ~1.1 GB model held by the llama.cpp worker isolate.
    _llamaEngine?.unload();
    super.dispose();
  }

  /// Picks the engine for the next digest run, honoring the Ajustes preference.
  /// Reads the preference and model status at call time, so changes apply without restarting.
  Future<EngineSelection> _selectEngine() {
    final llama = _llamaEngine ??= LlamaCppSummarizationEngine(
      config: LlamaCppConfig(modelPath: _modelStore.modelFile.path),
    );
    return _engineSelector.select(
      // Physical RAM is not exposed to Dart yet, so the 6 GB gate is skipped here.
      physicalMemoryBytes: null,
      preference: _enginePreference,
      languageTag: 'pt-BR',
      osBridge: _osBridge,
      llamaModelReady: _modelStore.status == ModelDownloadStatus.ready,
      llamaEngine: llama,
    );
  }

  Future<void> _syncActiveContext() async {
    final ctx = await widget.accountStore.activeContext();
    if (mounted) {
      setState(() => _activeContext = ctx);
      _maybeAutoRefreshDigest();
    }
  }

  Future<void> _loadPatterns() async {
    try {
      final jsonStr = await rootBundle.loadString('shared/OptOutPatterns.json');
      if (mounted) {
        setState(() {
          _loadedMatcher = OptOutMatcher.fromPatternsJson(jsonStr);
        });
        _maybeAutoRefreshDigest();
      }
    } catch (_) {
      // Keeps matcher null until loaded; fails closed if needed.
    }
  }

  void _maybeAutoRefreshDigest() {
    if (widget.digestController != null) return;
    final ctx = _activeContext;
    final matcher = _loadedMatcher;
    final active = widget.accountStore.activeAccount;
    if (ctx == null ||
        matcher == null ||
        active == null ||
        active.needsRelogin ||
        _digestController.isRunning) {
      return;
    }
    if (_autoRefreshedAccountKey == ctx.accountKey &&
        !_digestController.needsFullRefresh24h &&
        _digestController.authorCards.isNotEmpty) {
      return;
    }
    _autoRefreshedAccountKey = ctx.accountKey;
    _digestController.runDigest(
      context: ctx,
      matcher: matcher,
      manualExcludedIds: _manualExcludedIds,
    );
  }

  Widget? _buildOnboardingGateIfNeeded(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    if (_checkingCapabilities) {
      return Scaffold(
        backgroundColor: colors.background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                'Verificando suporte a IA no dispositivo…',
                style: TextStyle(color: colors.textSecondary, fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    final hasOsLlm = _osAvailability?.available == true;
    final hasQwen = _modelStore.status == ModelDownloadStatus.ready;

    // Step 1: Model check / download gate (before any other screen).
    if (hasOsLlm && !_osPromptAcknowledged && !hasQwen) {
      return Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SilverTapeCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.memory_rounded, size: 40, color: colors.accent),
                      const SizedBox(height: 16),
                      Text(
                        'Modelo nativo disponível',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Seu dispositivo possui suporte nativo a um modelo de linguagem local '
                        '(${_osAvailability?.providerName ?? 'sistema operacional'}). '
                        'Os resumos serão gerados diretamente no aparelho, sem enviar seus dados para fora.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: () =>
                            setState(() => _osPromptAcknowledged = true),
                        child: const Text('Continuar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (!hasOsLlm && !hasQwen) {
      final st = _modelStore.status;
      return Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SilverTapeCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.download_for_offline_outlined,
                        size: 40,
                        color: colors.accent,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Baixar modelo local (Qwen3-1.7B)',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Este aparelho não oferece um modelo de IA nativo compatível. '
                        'Para resumir seus posts com privacidade no próprio dispositivo, é necessário baixar o modelo Qwen3-1.7B (~1,11 GB).',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (st == ModelDownloadStatus.downloading) ...[
                        LinearProgressIndicator(
                          value: _modelStore.progressFraction,
                          backgroundColor: colors.surfaceAlt,
                          color: colors.accent,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Baixando… ${(_modelStore.progressFraction * 100).toStringAsFixed(0)}%',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _modelStore.cancelDownload,
                          child: Text(
                            'Cancelar download',
                            style: TextStyle(color: colors.danger),
                          ),
                        ),
                      ] else if (st == ModelDownloadStatus.verifying) ...[
                        const Center(child: CircularProgressIndicator()),
                        const SizedBox(height: 10),
                        Text(
                          'Verificando integridade (SHA-256)…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ] else ...[
                        if (_modelStore.errorMessage != null) ...[
                          Text(
                            _modelStore.errorMessage!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.danger,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        FilledButton.icon(
                          onPressed: () => _modelStore.downloadModel(),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Baixar agora'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Step 2: Account gate (before entering the main app).
    if (widget.accountStore.accounts.isEmpty) {
      return Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SilverTapeCard(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 40,
                        color: colors.accent,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Conectar conta do Fediverso',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Informe o endereço do seu servidor Mastodon ou compatível para entrar com OAuth.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _onboardingServerController,
                        enabled: !_onboardingLoggingIn,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Servidor',
                          hintText: 'ex: mastodon.social ou bolha.us',
                        ),
                        onSubmitted: (_) => _runOnboardingLogin(),
                      ),
                      if (_onboardingLoginError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _onboardingLoginError!,
                          style: TextStyle(color: colors.danger, fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed:
                            _onboardingLoggingIn ? null : _runOnboardingLogin,
                        icon: _onboardingLoggingIn
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.login_rounded, size: 18),
                        label: Text(
                          _onboardingLoggingIn
                              ? 'Autenticando…'
                              : 'Entrar (OAuth + PKCE)',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return null;
  }

  Future<void> _runOnboardingLogin() async {
    final server = _onboardingServerController.text.trim();
    if (server.isEmpty) {
      setState(() => _onboardingLoginError = 'Informe um servidor válido.');
      return;
    }
    setState(() {
      _onboardingLoggingIn = true;
      _onboardingLoginError = null;
    });
    try {
      final res = await _oauthCoordinator.login(server);
      await widget.accountStore.addAccount(
        res.account,
        res.accessToken,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _onboardingLoginError = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _onboardingLoggingIn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.accountStore, _modelStore]),
      builder: (context, _) {
        if (widget.enableOnboardingGate) {
          final gate = _buildOnboardingGateIfNeeded(context);
          if (gate != null) return gate;
        }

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
      SilverTapeDestination.digest => DigestScreen(
          accountStore: widget.accountStore,
          digestController: _digestController,
          onRefresh: () async {
            final ctx = await widget.accountStore.activeContext();
            if (ctx == null) return;
            await _digestController.runDigest(
              context: ctx,
              matcher: _loadedMatcher ?? OptOutMatcher(rules: const []),
              manualExcludedIds: _manualExcludedIds,
            );
          },
          onOpenSettings: () =>
              setState(() => _current = SilverTapeDestination.settings),
          onOpenItem: (item) {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ThreadScreen(
                  title: item.authorLabels.join(', '),
                  statusIds: item.statusIds,
                  backend: _backend,
                  accountContext: _activeContext,
                ),
              ),
            );
          },
          onOpenEntry: (entry) {
            final author = entry.targetStatus.account.displayName.isNotEmpty
                ? entry.targetStatus.account.displayName
                : entry.targetStatus.account.username;
            final boostedBy =
                entry.status.reblog != null ? entry.status.account : null;
            final boostedAt =
                entry.status.reblog != null ? entry.status.createdAt : null;
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ThreadScreen(
                  title: author,
                  statusIds: [entry.targetStatus.id],
                  initialStatuses: [entry.targetStatus],
                  backend: _backend,
                  accountContext: _activeContext,
                  boostedBy: boostedBy,
                  boostedAt: boostedAt,
                ),
              ),
            );
          },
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
      SilverTapeDestination.explore => ExploreScreen(
          backend: _backend,
          accountContext: _activeContext,
        ),
      SilverTapeDestination.compose => ComposeScreen(
          maxCharacters: active?.maxCharacters ?? 500,
          backend: _backend,
          accountContext: _activeContext,
        ),
      SilverTapeDestination.settings => _SettingsView(
          accountStore: widget.accountStore,
          oauthCoordinator: _oauthCoordinator,
          modelStore: _modelStore,
          enginePreference: _enginePreference,
          onEnginePreferenceChanged: (pref) =>
              setState(() => _enginePreference = pref),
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

class _SettingsView extends StatelessWidget {
  const _SettingsView({
    required this.accountStore,
    required this.oauthCoordinator,
    required this.modelStore,
    required this.enginePreference,
    required this.onEnginePreferenceChanged,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final AccountStore accountStore;
  final OAuthCoordinator oauthCoordinator;
  final ModelStore modelStore;
  final EnginePreference enginePreference;
  final ValueChanged<EnginePreference> onEnginePreferenceChanged;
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
                      onPressed: () => _showOAuthLoginDialog(context),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                      label: const Text('Adicionar conta (OAuth + PKCE)'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'MOTOR DE RESUMO (ON-DEVICE)',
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
                    for (final pref in <(EnginePreference, String)>[
                      (EnginePreference.auto, 'Automático (OS / llama.cpp)'),
                      (EnginePreference.forceLlamaCpp, 'Forçar llama.cpp'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: InkWell(
                            onTap: () => onEnginePreferenceChanged(pref.$1),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 6,
                              ),
                              decoration: BoxDecoration(
                                color: enginePreference == pref.$1
                                    ? colors.accentSoft
                                    : colors.surfaceAlt,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                pref.$2,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: enginePreference == pref.$1
                                      ? colors.accent
                                      : colors.textSecondary,
                                  fontSize: 11,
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
              const SizedBox(height: 10),
              ListenableBuilder(
                listenable: modelStore,
                builder: (context, _) {
                  final st = modelStore.status;
                  return SilverTapeCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    modelStore.entry.displayName,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${modelStore.entry.license} • ~1,11 GB • llama.cpp',
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SilverTapePill(
                              label: switch (st) {
                                ModelDownloadStatus.ready => 'Pronto',
                                ModelDownloadStatus.downloading => 'Baixando',
                                ModelDownloadStatus.verifying => 'Verificando',
                                ModelDownloadStatus.failed => 'Erro',
                                ModelDownloadStatus.notDownloaded => 'Não baixado',
                              },
                              tone: switch (st) {
                                ModelDownloadStatus.ready =>
                                  SilverTapePillTone.success,
                                ModelDownloadStatus.downloading ||
                                ModelDownloadStatus.verifying =>
                                  SilverTapePillTone.accent,
                                ModelDownloadStatus.failed =>
                                  SilverTapePillTone.danger,
                                ModelDownloadStatus.notDownloaded =>
                                  SilverTapePillTone.neutral,
                              },
                            ),
                          ],
                        ),
                        if (st == ModelDownloadStatus.downloading) ...[
                          const SizedBox(height: 10),
                          LinearProgressIndicator(
                            value: modelStore.progressFraction,
                            backgroundColor: colors.surfaceAlt,
                            color: colors.accent,
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: modelStore.cancelDownload,
                              child: Text(
                                'Cancelar download',
                                style: TextStyle(color: colors.danger),
                              ),
                            ),
                          ),
                        ] else if (st == ModelDownloadStatus.ready) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Modelo carregado no dispositivo. Os resumos são gerados localmente no seu aparelho, sem enviar seus posts para servidores externos.',
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ] else ...[
                          if (modelStore.errorMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              modelStore.errorMessage!,
                              style: TextStyle(
                                color: colors.danger,
                                fontSize: 11,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: () => modelStore.downloadModel(),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text('Baixar modelo (~1,11 GB)'),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 16),
              SilverTapeCard(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AcknowledgementsScreen(),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: colors.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Privacidade & Reconhecimentos (Licenças)',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.textSecondary,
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

  Future<void> _showOAuthLoginDialog(BuildContext context) async {
    final controller = TextEditingController(text: 'bolha.us');
    String? errorText;
    var loading = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !loading,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final colors = SilverTapeTheme.colorsOf(dialogContext);
            return AlertDialog(
              title: const Text('Conectar instância (OAuth + PKCE)'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: controller,
                    enabled: !loading,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Servidor do fediverso',
                      hintText: 'ex: bolha.us ou mastodon.social',
                    ),
                  ),
                  if (loading) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                  if (errorText != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorText!,
                      style: TextStyle(color: colors.danger, fontSize: 12),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed:
                      loading ? null : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: loading
                      ? null
                      : () async {
                          final raw = controller.text.trim();
                          if (raw.isEmpty) return;
                          setDialogState(() {
                            loading = true;
                            errorText = null;
                          });
                          try {
                            final res = await oauthCoordinator.login(raw);
                            await accountStore.addAccount(
                              res.account,
                              res.accessToken,
                            );
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop();
                            }
                          } catch (e) {
                            setDialogState(() {
                              loading = false;
                              errorText = e.toString();
                            });
                          }
                        },
                  child: const Text('Entrar no navegador'),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
  }
}
