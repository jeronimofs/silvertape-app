// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/silvertape_theme.dart';
import '../widgets/silvertape_ui.dart';

/// Displays the original posts/thread behind a Digest item or search result (§7.7).
class ThreadScreen extends StatefulWidget {
  const ThreadScreen({
    super.key,
    required this.title,
    required this.statusIds,
    this.initialStatuses = const [],
    this.backend,
    this.accountContext,
  });

  final String title;
  final List<String> statusIds;
  final List<FediverseStatus> initialStatuses;
  final FediverseBackend? backend;
  final AccountContext? accountContext;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  late List<FediverseStatus> _statuses;
  bool _loading = false;
  String? _error;
  final Set<String> _revealedCws = {};

  @override
  void initState() {
    super.initState();
    _statuses = List.of(widget.initialStatuses);
    if (widget.backend != null &&
        widget.accountContext != null &&
        widget.statusIds.isNotEmpty) {
      _loadContext();
    }
  }

  Future<void> _loadContext() async {
    setState(() {
      if (_statuses.isEmpty) {
        _loading = true;
      }
      _error = null;
    });
    try {
      final ctx = await widget.backend!.fetchStatusContext(
        widget.accountContext!,
        widget.statusIds.first,
      );
      if (!mounted) return;
      final seen = <String>{};
      final combined = <FediverseStatus>[];
      for (final s in [
        ...ctx.ancestors,
        ...widget.initialStatuses,
        ...ctx.descendants,
      ]) {
        if (seen.add(s.id)) {
          combined.add(s);
        }
      }
      setState(() {
        _statuses = combined;
        _loading = false;
      });
    } on FediverseApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (_statuses.isEmpty) {
          _error = e.statusCode == 404
              ? 'Este post não está mais disponível.'
              : e.message;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_statuses.isEmpty) {
          _error = e.toString();
        }
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(widget.title),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: SilverTapeTheme.maxReadingWidth,
          ),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? SilverTapeEmptyState(
                      icon: Icons.error_outline_rounded,
                      title: 'Thread indisponível',
                      message: _error!,
                    )
                  : _statuses.isEmpty
                      ? const SilverTapeEmptyState(
                          icon: Icons.forum_outlined,
                          title: 'Este post não está mais disponível',
                          message:
                              'O conteúdo original pode ter sido apagado pelo autor.',
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _statuses.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) =>
                              _buildStatusCard(_statuses[index]),
                        ),
        ),
      ),
    );
  }

  Widget _buildStatusCard(FediverseStatus status) {
    final colors = SilverTapeTheme.colorsOf(context);
    final author = status.account.displayName.isNotEmpty
        ? status.account.displayName
        : status.account.username;
    final hasCw = status.spoilerText.trim().isNotEmpty;
    final cwOpen = !hasCw || _revealedCws.contains(status.id);
    final parsed = HtmlContentConverter.parse(status.content);

    return SilverTapeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      author,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '@${status.account.acct}',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                _formatTime(status.createdAt),
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
            ],
          ),
          if (hasCw) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SilverTapePill(
                    label: 'CW: ${status.spoilerText}',
                    tone: SilverTapePillTone.accent,
                    icon: Icons.flag_outlined,
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    if (!_revealedCws.remove(status.id)) {
                      _revealedCws.add(status.id);
                    }
                  }),
                  child: Text(cwOpen ? 'Ocultar' : 'Mostrar'),
                ),
              ],
            ),
          ],
          if (cwOpen) ...[
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13.5,
                  height: 1.45,
                ),
                children: [
                  for (final seg in parsed.segments)
                    TextSpan(
                      text: seg.text,
                      style: TextStyle(
                        fontWeight: seg.bold ? FontWeight.w700 : null,
                        fontStyle: seg.italic ? FontStyle.italic : null,
                        color: seg.linkUrl != null ? colors.accent : null,
                      ),
                    ),
                ],
              ),
            ),
            for (final media in status.mediaAttachments) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  media.description != null && media.description!.isNotEmpty
                      ? '[${media.type}] ${media.description}'
                      : '[${media.type} anexo]',
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ),
            ],
          ],
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.border),
          const SizedBox(height: 8),
          Row(
            children: [
              _ActionChip(
                icon: Icons.chat_bubble_outline_rounded,
                count: status.repliesCount,
                onTap: null,
              ),
              const SizedBox(width: 16),
              _ActionChip(
                icon: Icons.repeat_rounded,
                count: status.reblogsCount,
                active: status.reblogged,
                onTap: () => _toggleReblog(status),
              ),
              const SizedBox(width: 16),
              _ActionChip(
                icon: Icons.star_outline_rounded,
                count: status.favouritesCount,
                active: status.favourited,
                onTap: () => _toggleFavourite(status),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Salvar',
                onPressed: () => _toggleBookmark(status),
                icon: Icon(
                  status.bookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  size: 18,
                  color: status.bookmarked
                      ? colors.accent
                      : colors.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _toggleFavourite(FediverseStatus status) async {
    if (widget.backend == null || widget.accountContext == null) return;
    final updated = await widget.backend!.favouriteStatus(
      widget.accountContext!,
      status.id,
    );
    _replaceStatus(updated);
  }

  Future<void> _toggleReblog(FediverseStatus status) async {
    if (widget.backend == null || widget.accountContext == null) return;
    final updated = await widget.backend!.reblogStatus(
      widget.accountContext!,
      status.id,
    );
    _replaceStatus(updated);
  }

  Future<void> _toggleBookmark(FediverseStatus status) async {
    if (widget.backend == null || widget.accountContext == null) return;
    final updated = await widget.backend!.bookmarkStatus(
      widget.accountContext!,
      status.id,
    );
    _replaceStatus(updated);
  }

  void _replaceStatus(FediverseStatus updated) {
    if (!mounted) return;
    setState(() {
      final idx = _statuses.indexWhere((s) => s.id == updated.id);
      if (idx >= 0) _statuses[idx] = updated;
    });
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.count,
    this.active = false,
    this.onTap,
  });

  final IconData icon;
  final int count;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final fg = active ? colors.accent : colors.textSecondary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 4),
            Text('$count', style: TextStyle(color: fg, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
