// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:http/http.dart' as http;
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
    this.boostedBy,
    this.boostedAt,
  });

  final String title;
  final List<String> statusIds;
  final List<FediverseStatus> initialStatuses;
  final FediverseBackend? backend;
  final AccountContext? accountContext;
  final FediverseAccount? boostedBy;
  final DateTime? boostedAt;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  late List<FediverseStatus> _statuses;
  bool _loading = false;
  String? _error;
  final Set<String> _revealedCws = {};
  final Map<String, PreviewCard?> _ogCache = {};
  final Set<String> _ogFetching = {};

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
                          itemCount: _threadedNodes().length +
                              (widget.boostedBy != null ? 1 : 0),
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            if (widget.boostedBy != null && index == 0) {
                              return _buildBoostBanner(
                                widget.boostedBy!,
                                widget.boostedAt,
                              );
                            }
                            final nodeIndex = widget.boostedBy != null
                                ? index - 1
                                : index;
                            final node = _threadedNodes()[nodeIndex];
                            return _buildStatusCard(node.status, node.depth);
                          },
                        ),
        ),
      ),
    );
  }

  List<_ThreadNode> _threadedNodes() {
    final byId = <String, FediverseStatus>{
      for (final s in _statuses) s.id: s,
    };
    final childrenByParent = <String, List<FediverseStatus>>{};
    final roots = <FediverseStatus>[];

    for (final s in _statuses) {
      final parentId = s.inReplyToId;
      if (parentId != null && parentId != s.id && byId.containsKey(parentId)) {
        childrenByParent.putIfAbsent(parentId, () => []).add(s);
      } else {
        roots.add(s);
      }
    }

    int byTime(FediverseStatus a, FediverseStatus b) =>
        a.createdAt.compareTo(b.createdAt);
    roots.sort(byTime);
    for (final list in childrenByParent.values) {
      list.sort(byTime);
    }

    final result = <_ThreadNode>[];
    final visited = <String>{};

    void visit(FediverseStatus status, int depth) {
      if (!visited.add(status.id)) return;
      result.add(_ThreadNode(status: status, depth: depth));
      final children = childrenByParent[status.id];
      if (children != null) {
        for (final child in children) {
          visit(child, depth + 1);
        }
      }
    }

    for (final root in roots) {
      visit(root, 0);
    }
    for (final s in _statuses) {
      visit(s, 0);
    }
    return result;
  }

  Widget _buildBoostBanner(FediverseAccount account, DateTime? boostedAt) {
    final colors = SilverTapeTheme.colorsOf(context);
    final name =
        account.displayName.isNotEmpty ? account.displayName : account.username;
    final when = boostedAt != null ? ' em ${_formatDateTime(boostedAt)}' : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.repeat_rounded, size: 18, color: colors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Retootado por $name (${_fullHandle(account)})$when',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _fullHandle(FediverseAccount account) {
    if (account.acct.contains('@')) return '@${account.acct}';
    final host = Uri.tryParse(account.url ?? '')?.host ?? '';
    return host.isNotEmpty ? '@${account.acct}@$host' : '@${account.acct}';
  }

  Widget _buildStatusCard(FediverseStatus status, int depth) {
    final colors = SilverTapeTheme.colorsOf(context);
    final author = status.account.displayName.isNotEmpty
        ? status.account.displayName
        : status.account.username;
    final handle = _fullHandle(status.account);
    final avatarUrl = status.account.avatar ?? '';
    final hasCw = status.spoilerText.trim().isNotEmpty;
    final cwOpen = !hasCw || _revealedCws.contains(status.id);
    final parsed = HtmlContentConverter.parse(status.content);
    final indent = depth.clamp(0, 5) * 16.0;

    final card = SilverTapeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: colors.accent.withValues(alpha: 0.16),
                backgroundImage:
                    avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                child: avatarUrl.isEmpty
                    ? Text(
                        author.isNotEmpty
                            ? author.substring(0, 1).toUpperCase()
                            : '?',
                        style: TextStyle(
                          color: colors.accent,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      author,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      handle,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _formatDateTime(status.createdAt),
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
              _buildMediaThumbnail(media),
            ],
            if (_resolvePreviewCard(status, parsed) case final preview?) ...[
              const SizedBox(height: 8),
              _buildLinkPreviewCard(preview),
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
              const SizedBox(width: 12),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Citar',
                onPressed: () => _openQuoteDialog(status),
                icon: Icon(
                  Icons.format_quote_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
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

    if (depth <= 0) return card;

    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: colors.accent.withValues(alpha: 0.45),
              width: 2,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: card,
        ),
      ),
    );
  }

  Future<void> _toggleFavourite(FediverseStatus status) async {
    if (widget.backend == null || widget.accountContext == null) return;
    final updated = status.favourited
        ? await widget.backend!.unfavouriteStatus(
            widget.accountContext!,
            status.id,
          )
        : await widget.backend!.favouriteStatus(
            widget.accountContext!,
            status.id,
          );
    _replaceStatus(updated);
  }

  Future<void> _toggleReblog(FediverseStatus status) async {
    if (widget.backend == null || widget.accountContext == null) return;
    final updated = status.reblogged
        ? await widget.backend!.unreblogStatus(
            widget.accountContext!,
            status.id,
          )
        : await widget.backend!.reblogStatus(
            widget.accountContext!,
            status.id,
          );
    _replaceStatus(updated);
  }

  Future<void> _toggleBookmark(FediverseStatus status) async {
    if (widget.backend == null || widget.accountContext == null) return;
    final updated = status.bookmarked
        ? await widget.backend!.unbookmarkStatus(
            widget.accountContext!,
            status.id,
          )
        : await widget.backend!.bookmarkStatus(
            widget.accountContext!,
            status.id,
          );
    _replaceStatus(updated);
  }

  Future<void> _openQuoteDialog(FediverseStatus status) async {
    if (widget.backend == null || widget.accountContext == null) return;
    final colors = SilverTapeTheme.colorsOf(context);
    final controller = TextEditingController();
    final author = status.account.displayName.isNotEmpty
        ? status.account.displayName
        : status.account.username;
    final excerpt = HtmlContentConverter.toPlainText(status.content);

    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          'Citar $author',
          style: TextStyle(color: colors.textPrimary, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              maxLines: 4,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Escreva seu comentário sobre este post…',
              ),
            ),
            if (excerpt.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  excerpt,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.textSecondary, fontSize: 11.5),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Publicar citação'),
          ),
        ],
      ),
    );

    if (text == null || text.isEmpty || !mounted) return;
    final refUrl = status.url ?? status.uri;
    final fullText = refUrl.isNotEmpty ? '$text\n\n$refUrl' : text;
    try {
      await widget.backend!.createStatus(
        widget.accountContext!,
        CreateStatusRequest(
          status: fullText,
          idempotencyKey:
              'quote-${status.id}-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Citação publicada!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao citar: $e')),
        );
      }
    }
  }

  void _replaceStatus(FediverseStatus updated) {
    if (!mounted) return;
    setState(() {
      final idx = _statuses.indexWhere((s) => s.id == updated.id);
      if (idx >= 0) _statuses[idx] = updated;
    });
  }

  PreviewCard? _resolvePreviewCard(
    FediverseStatus status,
    ParsedHtmlContent parsed,
  ) {
    if (status.card != null && status.card!.title.isNotEmpty) {
      return status.card;
    }
    String? firstExternalUrl;
    for (final seg in parsed.segments) {
      final url = seg.linkUrl;
      if (url == null || url.isEmpty) continue;
      final uri = Uri.tryParse(url);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        continue;
      }
      // Skip @mention, #tag, and Fediverse profile/tag URLs.
      final trimmed = seg.text.trim();
      final pathLower = uri.path.toLowerCase();
      if (trimmed.startsWith('@') ||
          trimmed.startsWith('#') ||
          uri.pathSegments.any((s) => s.startsWith('@')) ||
          pathLower.startsWith('/users/') ||
          pathLower.startsWith('/tags/') ||
          pathLower.startsWith('/tag/')) {
        continue;
      }
      firstExternalUrl = url;
      break;
    }
    if (firstExternalUrl == null) return null;
    if (_ogCache.containsKey(firstExternalUrl)) {
      return _ogCache[firstExternalUrl];
    }
    if (_ogFetching.add(firstExternalUrl)) {
      _fetchOpenGraphPreview(firstExternalUrl);
    }
    return null;
  }

  Future<void> _fetchOpenGraphPreview(String url) async {
    try {
      final uri = Uri.parse(url);
      final resp = await http.get(uri).timeout(const Duration(seconds: 5));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final body = resp.body;
        final title = _extractMeta(body, 'og:title') ??
            _extractMeta(body, 'twitter:title') ??
            _extractHtmlTitle(body);
        final desc = _extractMeta(body, 'og:description') ??
            _extractMeta(body, 'twitter:description') ??
            '';
        final image = _extractMeta(body, 'og:image') ??
            _extractMeta(body, 'twitter:image');
        if (title != null && title.isNotEmpty) {
          _ogCache[url] = PreviewCard(
            url: url,
            title: title,
            description: desc,
            image: image,
            providerName: uri.host,
          );
        } else {
          _ogCache[url] = null;
        }
      } else {
        _ogCache[url] = null;
      }
    } catch (_) {
      _ogCache[url] = null;
    } finally {
      _ogFetching.remove(url);
      if (mounted) setState(() {});
    }
  }

  String? _extractMeta(String html, String property) {
    final pattern = RegExp(
      '<meta[^>]+(?:property|name)=["\']${RegExp.escape(property)}["\'][^>]+content=["\']([^"\']+)["\']',
      caseSensitive: false,
    );
    final m = pattern.firstMatch(html);
    if (m != null) return m.group(1)?.trim();
    final reversePattern = RegExp(
      '<meta[^>]+content=["\']([^"\']+)["\'][^>]+(?:property|name)=["\']${RegExp.escape(property)}["\']',
      caseSensitive: false,
    );
    return reversePattern.firstMatch(html)?.group(1)?.trim();
  }

  String? _extractHtmlTitle(String html) {
    final m = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    return m?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  Widget _buildLinkPreviewCard(PreviewCard card) {
    final colors = SilverTapeTheme.colorsOf(context);
    final domain = (card.providerName != null && card.providerName!.isNotEmpty)
        ? card.providerName!
        : (Uri.tryParse(card.url)?.host ?? card.url);
    final imageUrl = card.image ?? '';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (imageUrl.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: Image.network(
                imageUrl,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  domain,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  card.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (card.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    card.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaThumbnail(MediaAttachment media) {
    final colors = SilverTapeTheme.colorsOf(context);
    final thumbUrl =
        (media.previewUrl != null && media.previewUrl!.isNotEmpty)
            ? media.previewUrl!
            : (media.url ?? '');
    final fullUrl =
        (media.url != null && media.url!.isNotEmpty) ? media.url! : thumbUrl;
    final alt = media.description?.trim() ?? '';
    final isVideo = media.type == 'video' || media.type == 'gifv';

    return InkWell(
      onTap: fullUrl.isNotEmpty
          ? () => _openMediaViewer(fullUrl, alt)
          : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: colors.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: thumbUrl.isNotEmpty
            ? Stack(
                alignment: Alignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: Image.network(
                      thumbUrl,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      semanticLabel: alt.isNotEmpty ? alt : null,
                      errorBuilder: (_, _, _) => Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          '[${media.type} anexo]',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isVideo)
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  if (alt.isNotEmpty)
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: Semantics(
                        button: true,
                        label: 'Descrição alternativa da mídia',
                        child: Material(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(6),
                          child: InkWell(
                            onTap: () => _openAltTextDialog(alt),
                            borderRadius: BorderRadius.circular(6),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              child: Text(
                                'ALT',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              )
            : Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '[${media.type} anexo]',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (alt.isNotEmpty)
                      Semantics(
                        button: true,
                        label: 'Descrição alternativa da mídia',
                        child: TextButton(
                          onPressed: () => _openAltTextDialog(alt),
                          child: const Text('ALT'),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }

  void _openAltTextDialog(String altText) {
    final colors = SilverTapeTheme.colorsOf(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          'Texto alternativo (ALT)',
          style: TextStyle(color: colors.textPrimary, fontSize: 16),
        ),
        content: SingleChildScrollView(
          child: SelectableText(
            altText,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              height: 1.45,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  void _openMediaViewer(String url, String altText) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(12),
          child: Stack(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 4.0,
                      child: Image.network(
                        url,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Não foi possível carregar a mídia.',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (altText.isNotEmpty)
                    Container(
                      width: double.infinity,
                      color: Colors.black87,
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        altText,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                  ),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final dd = local.day.toString().padLeft(2, '0');
    final mo = local.month.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$dd/$mo $hh:$mm';
  }
}

class _ThreadNode {
  const _ThreadNode({required this.status, required this.depth});

  final FediverseStatus status;
  final int depth;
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
