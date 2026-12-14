// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:summarization_kit/summarization_kit.dart';

import '../accounts/account_models.dart';
import '../theme/silvertape_theme.dart';
import '../widgets/silvertape_ui.dart';
import 'digest_store.dart';

/// Home Digest screen (§7.8).
class DigestScreen extends StatefulWidget {
  const DigestScreen({
    super.key,
    required this.accountStore,
    required this.digestController,
    required this.onRefresh,
    required this.onOpenSettings,
    this.onOpenItem,
    this.onOpenEntry,
  });

  final AccountStore accountStore;
  final DigestController digestController;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenSettings;
  final ValueChanged<DigestItem>? onOpenItem;
  final ValueChanged<DigestTootEntry>? onOpenEntry;

  @override
  State<DigestScreen> createState() => _DigestScreenState();
}

class _DigestScreenState extends State<DigestScreen> {
  double _bottomPullProgress = 0;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final active = widget.accountStore.activeAccount;

    final trailing = active == null
        ? const SilverTapePill(
            label: 'Sem conta',
            tone: SilverTapePillTone.neutral,
          )
        : PopupMenuButton<String>(
            onSelected: widget.accountStore.selectAccount,
            itemBuilder: (context) => [
              for (final acc in widget.accountStore.accounts)
                PopupMenuItem<String>(
                  value: acc.accountKey,
                  child: Text('@${acc.handle}'),
                ),
            ],
            child: SilverTapePill(
              label: '@${active.handle}',
              tone: active.needsRelogin
                  ? SilverTapePillTone.danger
                  : SilverTapePillTone.accent,
            ),
          );

    return Column(
      children: [
        SilverTapeHeader(title: 'Digest', trailing: trailing),
        Expanded(
          child: active == null
              ? SilverTapeEmptyState(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Bem-vindo ao SilverTape',
                  message:
                      'Adicione uma conta Mastodon ou compatível nos Ajustes para gerar resumos locais do que você segue.',
                  actionLabel: 'Ir para Ajustes',
                  onAction: widget.onOpenSettings,
                )
              : active.needsRelogin
                  ? SilverTapeEmptyState(
                      icon: Icons.lock_reset_outlined,
                      title: 'Sessão expirada (401)',
                      message:
                          'A conta @${active.handle} precisa autenticar novamente para continuar.',
                      actionLabel: 'Gerenciar contas',
                      onAction: widget.onOpenSettings,
                    )
                  : ListenableBuilder(
                      listenable: widget.digestController,
                      builder: (context, _) {
                        return NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            final metrics = notification.metrics;
                            final overscroll =
                                metrics.pixels - metrics.maxScrollExtent;
                            if (widget.digestController.hasMoreHistory &&
                                !widget.digestController.isRunning &&
                                overscroll > 0) {
                              final nextProgress =
                                  (overscroll / 56.0).clamp(0.0, 1.0);
                              if ((nextProgress - _bottomPullProgress).abs() >
                                  0.05) {
                                setState(
                                    () => _bottomPullProgress = nextProgress);
                              }
                              if (overscroll > 56) {
                                _bottomPullProgress = 0;
                                widget.digestController.loadMore24h();
                              }
                            } else if (_bottomPullProgress != 0 &&
                                overscroll <= 0) {
                              setState(() => _bottomPullProgress = 0);
                            }
                            return false;
                          },
                          child: RefreshIndicator(
                            onRefresh: widget.onRefresh,
                            child: ListView(
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              padding: const EdgeInsets.all(16),
                              children: [
                              _TopActionRow(
                                engineName: widget.digestController.engineLabel,
                                isRunning: widget.digestController.isRunning,
                                onRefresh: widget.onRefresh,
                              ),
                              if (widget.digestController.isRunning &&
                                  widget.digestController.progress != null) ...[
                                const SizedBox(height: 12),
                                _ProgressCard(
                                  progress: widget.digestController.progress!,
                                  onCancel: widget.digestController.cancel,
                                ),
                              ],
                              if (widget.digestController.errorMessage != null) ...[
                                const SizedBox(height: 12),
                                SilverTapeCard(
                                  child: Text(
                                    widget.digestController.errorMessage!,
                                    style: TextStyle(
                                      color: colors.danger,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              if (widget.digestController.authorCards.isEmpty &&
                                  widget.digestController.items.isEmpty &&
                                  !widget.digestController.isRunning)
                                SilverTapeEmptyState(
                                  icon: Icons.auto_awesome_outlined,
                                  title: 'Nenhum resumo ainda',
                                  message:
                                      'Toque em "Atualizar" para buscar posts das últimas 24h e extrair os assuntos no seu dispositivo.',
                                  actionLabel: 'Atualizar agora',
                                  onAction: widget.onRefresh,
                                )
                              else if (widget.digestController.authorCards.isNotEmpty) ...[
                                for (final card
                                    in widget.digestController.authorCards) ...[
                                  _DigestAuthorCardWidget(
                                    card: card,
                                    onOpenEntry: widget.onOpenEntry,
                                  ),
                                  const SizedBox(height: 10),
                                ],
                                if (widget.digestController.isLoadingMore ||
                                    _bottomPullProgress > 0.05) ...[
                                  const SizedBox(height: 8),
                                  Center(
                                    child: SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: colors.accent,
                                        value: widget
                                                .digestController.isLoadingMore
                                            ? null
                                            : _bottomPullProgress,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                              ] else
                                for (final item in widget.digestController.items) ...[
                                  _DigestItemCard(
                                    item: item,
                                    onTap: widget.onOpenItem != null
                                        ? () => widget.onOpenItem!(item)
                                        : null,
                                  ),
                                  const SizedBox(height: 10),
                                ],
                              const SizedBox(height: 10),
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
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _TopActionRow extends StatelessWidget {
  const _TopActionRow({
    required this.engineName,
    required this.isRunning,
    required this.onRefresh,
  });

  final String engineName;
  final bool isRunning;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        SilverTapePill(
          label: engineName,
          tone: SilverTapePillTone.accent,
        ),
        FilledButton.icon(
          onPressed: isRunning ? null : onRefresh,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Atualizar'),
        ),
      ],
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.progress,
    required this.onCancel,
  });

  final DigestRunProgress progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return SilverTapeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  progress.stageLabel,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: onCancel,
                child: Text(
                  'Cancelar',
                  style: TextStyle(color: colors.danger, fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: progress.fraction,
            backgroundColor: colors.surfaceAlt,
            color: colors.accent,
            borderRadius: BorderRadius.circular(999),
          ),
        ],
      ),
    );
  }
}

class _DigestAuthorCardWidget extends StatelessWidget {
  const _DigestAuthorCardWidget({
    required this.card,
    this.onOpenEntry,
  });

  final DigestAuthorCard card;
  final ValueChanged<DigestTootEntry>? onOpenEntry;

  String _fullHandle(FediverseAccount account) {
    if (account.acct.contains('@')) return '@${account.acct}';
    final host = Uri.tryParse(account.url ?? '')?.host ?? '';
    return host.isNotEmpty ? '@${account.acct}@$host' : '@${account.acct}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final account = card.account;
    final displayName =
        account.displayName.isNotEmpty ? account.displayName : account.username;
    final handle = _fullHandle(account);
    final avatarUrl = account.avatar ?? '';

    return SilverTapeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: colors.accent.withValues(alpha: 0.16),
                backgroundImage:
                    avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                child: avatarUrl.isEmpty
                    ? Text(
                        displayName.isNotEmpty
                            ? displayName.substring(0, 1).toUpperCase()
                            : '?',
                        style: TextStyle(
                          color: colors.accent,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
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
                      displayName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      handle,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < card.entries.length; i++) ...[
            if (i > 0)
              Divider(
                height: 12,
                color: colors.border.withValues(alpha: 0.4),
              ),
            _DigestTootRow(
              entry: card.entries[i],
              onTap: onOpenEntry != null
                  ? () => onOpenEntry!(card.entries[i])
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _DigestTootRow extends StatelessWidget {
  const _DigestTootRow({
    required this.entry,
    this.onTap,
  });

  final DigestTootEntry entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final local = entry.createdAt.toLocal();
    final dd = local.day.toString().padLeft(2, '0');
    final mo = local.month.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final timestamp = '$dd/$mo $hh:$mm';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: entry.isSummarizing
                  ? Row(
                      children: [
                        Text(
                          '$timestamp: Resumindo',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13.5,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.accent,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      '$timestamp: ${entry.subject ?? ''}',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _DigestItemCard extends StatelessWidget {
  const _DigestItemCard({
    required this.item,
    this.onTap,
  });

  final DigestItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final authorsText = item.authorLabels.join(', ');
    final postCount = item.statusIds.length;
    final hh = item.newestPostAt.toLocal().hour.toString().padLeft(2, '0');
    final mm = item.newestPostAt.toLocal().minute.toString().padLeft(2, '0');

    return SilverTapeCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  authorsText,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SilverTapePill(
                label: '$postCount ${postCount == 1 ? 'post' : 'posts'}',
                tone: SilverTapePillTone.neutral,
              ),
            ],
          ),
          if (item.contentWarning != null) ...[
            const SizedBox(height: 8),
            SilverTapePill(
              label: 'CW: ${item.contentWarning}',
              tone: SilverTapePillTone.accent,
              icon: Icons.flag_outlined,
            ),
          ],
          const SizedBox(height: 8),
          Text(
            item.summaryText,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$hh:$mm',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                ),
              ),
              Text(
                'Ler thread original →',
                style: TextStyle(
                  color: colors.accent,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
