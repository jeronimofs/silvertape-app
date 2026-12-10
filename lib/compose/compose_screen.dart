// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/silvertape_theme.dart';
import '../widgets/silvertape_ui.dart';

/// Stateful resumable sender for multi-part threads (§10).
class ResumableThreadSender {
  ResumableThreadSender({
    required this.backend,
    required this.context,
    required this.parts,
    required this.visibility,
    this.followUpUnlisted = false,
    this.spoilerText,
    this.language = 'pt',
    String? batchId,
  }) : batchId = batchId ?? DateTime.now().microsecondsSinceEpoch.toString();

  final FediverseBackend backend;
  final AccountContext context;
  final List<String> parts;
  final String visibility;
  final bool followUpUnlisted;
  final String? spoilerText;
  final String language;
  final String batchId;

  int sentCount = 0;
  String? lastPostedId;

  bool get isComplete => sentCount >= parts.length;

  /// Sends remaining parts starting from [sentCount] with stable `Idempotency-Key`s.
  Future<void> sendRemaining() async {
    for (var i = sentCount; i < parts.length; i++) {
      final partVisibility =
          (i > 0 && followUpUnlisted && visibility == 'public')
              ? 'unlisted'
              : visibility;
      final created = await backend.createStatus(
        context,
        CreateStatusRequest(
          status: parts[i],
          idempotencyKey: '$batchId-part-$i',
          inReplyToId: lastPostedId,
          visibility: partVisibility,
          spoilerText: spoilerText,
          language: language,
        ),
      );
      lastPostedId = created.id;
      sentCount = i + 1;
    }
  }
}

/// Long-thread composer with live `ThreadSplitter` preview (§10).
class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    this.maxCharacters = 500,
    this.backend,
    this.accountContext,
  });

  final int maxCharacters;
  final FediverseBackend? backend;
  final AccountContext? accountContext;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  final TextEditingController _textController = TextEditingController();
  final TextEditingController _cwController = TextEditingController();
  bool _numberParts = true;
  bool _showCw = false;
  bool _followUpUnlisted = false;
  String _visibility = 'public';
  bool _sending = false;
  String? _statusMessage;
  ResumableThreadSender? _pendingSender;

  @override
  void dispose() {
    _textController.dispose();
    _cwController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    final splitter = ThreadSplitter(
      maxCharacters: widget.maxCharacters,
      numberParts: _numberParts,
    );
    final parts = splitter.split(_textController.text);

    return Column(
      children: [
        SilverTapeHeader(
          title: parts.length > 1
              ? 'Novo post (Thread · ${parts.length})'
              : 'Novo post',
          trailing: FilledButton(
            onPressed: (_sending ||
                    parts.isEmpty ||
                    widget.backend == null ||
                    widget.accountContext == null)
                ? null
                : () => _publish(parts),
            child: Text(
              _pendingSender != null && !_pendingSender!.isComplete
                  ? 'Retomar (${_pendingSender!.sentCount}/${parts.length})'
                  : 'Publicar',
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SilverTapeCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        DropdownButton<String>(
                          value: _visibility,
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(
                              value: 'public',
                              child: Text('Público'),
                            ),
                            DropdownMenuItem(
                              value: 'unlisted',
                              child: Text('Não listado'),
                            ),
                            DropdownMenuItem(
                              value: 'private',
                              child: Text('Seguidores'),
                            ),
                            DropdownMenuItem(
                              value: 'direct',
                              child: Text('Direto'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _visibility = v);
                          },
                        ),
                        FilterChip(
                          label: const Text('Numerar (1/n)'),
                          selected: _numberParts,
                          onSelected: (v) => setState(() => _numberParts = v),
                        ),
                        FilterChip(
                          label: const Text('CW'),
                          selected: _showCw,
                          onSelected: (v) => setState(() => _showCw = v),
                        ),
                        if (_visibility == 'public')
                          FilterChip(
                            label: const Text('Seguintes não listados'),
                            selected: _followUpUnlisted,
                            onSelected: (v) =>
                                setState(() => _followUpUnlisted = v),
                          ),
                      ],
                    ),
                    if (_showCw) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _cwController,
                        decoration: const InputDecoration(
                          labelText: 'Aviso de conteúdo (CW)',
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: _textController,
                      maxLines: 6,
                      onChanged: (_) => setState(() {
                        _pendingSender = null;
                        _statusMessage = null;
                      }),
                      decoration: const InputDecoration(
                        hintText:
                            'Escreva seu post ou texto longo — o SilverTape divide automaticamente em uma thread…',
                      ),
                    ),
                  ],
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                SilverTapeCard(
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ),
              ],
              if (parts.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'PRÉVIA (${parts.length} ${parts.length == 1 ? 'PARTE' : 'PARTES'})',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < parts.length; i++) ...[
                  SilverTapeCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Parte ${i + 1}/${parts.length}',
                              style: TextStyle(
                                color: colors.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${splitter.countMastodonCharacters(parts[i])} / ${widget.maxCharacters}',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          parts[i],
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _publish(List<String> parts) async {
    setState(() {
      _sending = true;
      _statusMessage = 'Publicando…';
    });
    _pendingSender ??= ResumableThreadSender(
      backend: widget.backend!,
      context: widget.accountContext!,
      parts: parts,
      visibility: _visibility,
      followUpUnlisted: _followUpUnlisted,
      spoilerText: _showCw ? _cwController.text.trim() : null,
    );
    try {
      await _pendingSender!.sendRemaining();
      if (!mounted) return;
      _textController.clear();
      _cwController.clear();
      setState(() {
        _pendingSender = null;
        _statusMessage = 'Thread publicada com sucesso.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Falha na parte ${_pendingSender!.sentCount + 1}. Toque em Retomar para continuar sem duplicar: $e';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}
