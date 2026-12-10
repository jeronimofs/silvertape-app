// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/silvertape_theme.dart';
import '../thread/thread_screen.dart';
import '../widgets/silvertape_ui.dart';

/// Unified Search (with remote URL resolution) & Notifications screen (§5.1).
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    super.key,
    this.backend,
    this.accountContext,
  });

  final FediverseBackend? backend;
  final AccountContext? accountContext;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  final TextEditingController _searchController = TextEditingController();
  SearchResults? _searchResults;
  List<FediverseNotification> _notifications = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.backend != null && widget.accountContext != null) {
      _loadNotifications();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadNotifications() async {
    setState(() => _loading = true);
    try {
      final page = await widget.backend!.fetchNotifications(
        widget.accountContext!,
      );
      if (!mounted) return;
      setState(() {
        _notifications = page.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _runSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      setState(() => _searchResults = null);
      return;
    }
    if (widget.backend == null || widget.accountContext == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.backend!.search(
        widget.accountContext!,
        q,
        resolve: q.startsWith('https://') || q.contains('@'),
      );
      if (!mounted) return;
      setState(() {
        _searchResults = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Column(
      children: [
        const SilverTapeHeader(title: 'Explorar & Notificações'),
        Expanded(
          child: widget.accountContext == null
              ? const SilverTapeEmptyState(
                  icon: Icons.search_rounded,
                  title: 'Busca e notificações',
                  message:
                      'Conecte uma conta nos Ajustes para buscar perfis, #hashtags, resolver URLs remotas e ver notificações.',
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    TextField(
                      controller: _searchController,
                      onSubmitted: _runSearch,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText:
                            'Buscar contas, #hashtags ou colar URL remota…',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        suffixIcon: _searchResults != null
                            ? IconButton(
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchResults = null);
                                },
                                icon: const Icon(Icons.close_rounded, size: 18),
                              )
                            : null,
                      ),
                    ),
                    if (_loading) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      SilverTapeCard(
                        child: Text(
                          _error!,
                          style: TextStyle(color: colors.danger, fontSize: 12),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (_searchResults != null)
                      _buildSearchResults(colors)
                    else
                      _buildNotificationsList(colors),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildSearchResults(SilverTapeColors colors) {
    final res = _searchResults!;
    if (res.accounts.isEmpty && res.statuses.isEmpty && res.hashtags.isEmpty) {
      return const SilverTapeEmptyState(
        icon: Icons.search_off_rounded,
        title: 'Sem resultados',
        message: 'Nenhum perfil, hashtag ou post encontrado.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final acc in res.accounts) ...[
          SilverTapeCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        acc.displayName.isNotEmpty
                            ? acc.displayName
                            : acc.username,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '@${acc.acct}',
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
          ),
          const SizedBox(height: 8),
        ],
        for (final status in res.statuses) ...[
          SilverTapeCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ThreadScreen(
                  title: 'Post',
                  statusIds: [status.id],
                  initialStatuses: [status],
                  backend: widget.backend,
                  accountContext: widget.accountContext,
                ),
              ),
            ),
            child: Text(
              HtmlContentConverter.toPlainText(status.content),
              style: TextStyle(color: colors.textPrimary, fontSize: 13),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildNotificationsList(SilverTapeColors colors) {
    if (_notifications.isEmpty) {
      return const SilverTapeEmptyState(
        icon: Icons.notifications_none_rounded,
        title: 'Nenhuma notificação',
        message: 'Menções, impulsos e favoritos aparecerão aqui.',
      );
    }

    return SilverTapeCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < _notifications.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.border),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _iconFor(_notifications[i].type),
                    size: 18,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_notifications[i].account.displayName} (${_notifications[i].type})',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (_notifications[i].status != null)
                          Text(
                            HtmlContentConverter.toPlainText(
                              _notifications[i].status!.content,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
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
            ),
          ],
        ],
      ),
    );
  }

  IconData _iconFor(String type) {
    return switch (type) {
      'reblog' => Icons.repeat_rounded,
      'favourite' => Icons.star_outline_rounded,
      'mention' => Icons.alternate_email_rounded,
      'follow' => Icons.person_add_alt_1_rounded,
      _ => Icons.notifications_none_rounded,
    };
  }
}
