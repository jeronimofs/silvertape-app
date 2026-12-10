// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/silvertape_theme.dart';
import '../widgets/silvertape_ui.dart';

enum FollowingFilter { all, summarized, excluded }

/// Evaluated entry for the Following screen ("the red list", §7.4).
class FollowingEntry {
  const FollowingEntry({
    required this.account,
    required this.autoEvaluation,
    required this.manuallyExcluded,
  });

  final FediverseAccount account;
  final OptOutEvaluation autoEvaluation;
  final bool manuallyExcluded;

  bool get isAutoExcluded => !autoEvaluation.eligible;
  bool get isExcluded => isAutoExcluded || manuallyExcluded;

  String get statusLabel {
    if (isAutoExcluded) {
      return autoEvaluation.reason ?? 'Não resumido: opt-out de IA no perfil';
    }
    if (manuallyExcluded) {
      return 'Não resumido: excluído manualmente por você';
    }
    return 'Elegível para resumo local';
  }
}

/// Following screen showing every followed account with red opt-out markers (§7.4).
class FollowingScreen extends StatefulWidget {
  const FollowingScreen({
    super.key,
    required this.accounts,
    required this.matcher,
    this.manualExcludedIds = const {},
    this.onToggleManualExclude,
  });

  final List<FediverseAccount> accounts;
  final OptOutMatcher matcher;
  final Set<String> manualExcludedIds;
  final ValueChanged<String>? onToggleManualExclude;

  @override
  State<FollowingScreen> createState() => _FollowingScreenState();
}

class _FollowingScreenState extends State<FollowingScreen> {
  FollowingFilter _filter = FollowingFilter.all;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final entries = [
      for (final acc in widget.accounts)
        FollowingEntry(
          account: acc,
          autoEvaluation: widget.matcher.evaluateAccount(acc),
          manuallyExcluded: widget.manualExcludedIds.contains(acc.id),
        ),
    ];

    final excludedCount = entries.where((e) => e.isExcluded).length;
    final filtered = entries.where((e) {
      return switch (_filter) {
        FollowingFilter.all => true,
        FollowingFilter.summarized => !e.isExcluded,
        FollowingFilter.excluded => e.isExcluded,
      };
    }).toList(growable: false);

    return Column(
      children: [
        SilverTapeHeader(
          title: 'Seguindo (${entries.length})',
          trailing: excludedCount > 0
              ? SilverTapePill(
                  label: '$excludedCount excluídos',
                  tone: SilverTapePillTone.danger,
                  icon: Icons.block_outlined,
                )
              : null,
        ),
        Expanded(
          child: entries.isEmpty
              ? const SilverTapeEmptyState(
                  icon: Icons.group_outlined,
                  title: 'Nenhum perfil carregado',
                  message:
                      'Conecte uma conta e atualize o Digest para listar quem você segue e verificar opt-outs de IA.',
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _SegmentedFilter(
                      current: _filter,
                      onChanged: (f) => setState(() => _filter = f),
                    ),
                    const SizedBox(height: 12),
                    SilverTapeCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < filtered.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: colors.border),
                            _FollowingRow(
                              entry: filtered[i],
                              onTap: () => _showDetailDialog(
                                context,
                                filtered[i],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _showDetailDialog(
    BuildContext context,
    FollowingEntry entry,
  ) async {
    final colors = SilverTapeTheme.colorsOf(context);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          entry.account.displayName.isNotEmpty
              ? entry.account.displayName
              : entry.account.username,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '@${entry.account.acct}',
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 10),
            Text(
              entry.statusLabel,
              style: TextStyle(
                color: entry.isExcluded ? colors.danger : colors.success,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (entry.autoEvaluation.matchedText != null &&
                entry.autoEvaluation.matchedText!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Trecho detectado: "${entry.autoEvaluation.matchedText}"',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
            if (entry.isAutoExcluded) ...[
              const SizedBox(height: 8),
              Text(
                'Contas com opt-out automático nunca podem ser re-incluídas.',
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
            ],
          ],
        ),
        actions: [
          if (!entry.isAutoExcluded && widget.onToggleManualExclude != null)
            TextButton(
              onPressed: () {
                widget.onToggleManualExclude!(entry.account.id);
                Navigator.of(context).pop();
              },
              child: Text(
                entry.manuallyExcluded
                    ? 'Remover exclusão manual'
                    : 'Excluir manualmente',
              ),
            ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }
}

class _SegmentedFilter extends StatelessWidget {
  const _SegmentedFilter({
    required this.current,
    required this.onChanged,
  });

  final FollowingFilter current;
  final ValueChanged<FollowingFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final item in <(FollowingFilter, String)>[
            (FollowingFilter.all, 'Todos'),
            (FollowingFilter.summarized, 'Resumidos'),
            (FollowingFilter.excluded, 'Não resumidos'),
          ])
            Expanded(
              child: InkWell(
                onTap: () => onChanged(item.$1),
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: current == item.$1
                        ? colors.surface
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    item.$2,
                    style: TextStyle(
                      color: current == item.$1
                          ? colors.textPrimary
                          : colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FollowingRow extends StatelessWidget {
  const _FollowingRow({
    required this.entry,
    required this.onTap,
  });

  final FollowingEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final name = entry.account.displayName.isNotEmpty
        ? entry.account.displayName
        : entry.account.username;
    final excluded = entry.isExcluded;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: excluded ? colors.dangerSoft : colors.accentSoft,
              child: Icon(
                excluded ? Icons.block_outlined : Icons.person_outline_rounded,
                size: 18,
                color: excluded ? colors.danger : colors.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (excluded) ...[
                        Icon(
                          Icons.block_outlined,
                          size: 14,
                          color: colors.danger,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: excluded ? colors.danger : colors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SilverTapePill(
                        label: excluded ? 'Opt-out IA' : 'Incluído',
                        tone: excluded
                            ? SilverTapePillTone.danger
                            : SilverTapePillTone.success,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@${entry.account.acct}',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.statusLabel,
                    style: TextStyle(
                      color: excluded ? colors.danger : colors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
