// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:material_ui/material_ui.dart';

import '../theme/silvertape_theme.dart';
import '../widgets/silvertape_ui.dart';

/// Displays Privacy ("Data Not Collected"), Acknowledgements, and Contact info (§3.2, §9, §13).
class AcknowledgementsScreen extends StatelessWidget {
  const AcknowledgementsScreen({super.key});

  static const List<({String name, String license, String detail})> _notices = [
    (
      name: 'SilverTape',
      license: 'PolyForm Noncommercial 1.0.0',
      detail: 'Copyright 2026 Jerônimo Fagundes da Silva (github.com/jeronimofs/silvertape-app)',
    ),
    (
      name: 'Flutter & Dart SDK',
      license: 'BSD-3-Clause',
      detail: 'https://flutter.dev',
    ),
    (
      name: 'llama.cpp (tag b4856)',
      license: 'MIT',
      detail: 'https://github.com/ggml-org/llama.cpp',
    ),
    (
      name: 'Qwen3-1.7B / Qwen2.5-1.5B-Instruct (GGUF)',
      license: 'Apache-2.0',
      detail: 'Model weights by Qwen Team (Alibaba Cloud), executed locally on-device.',
    ),
    (
      name: 'http, crypto, ffi, characters, meta',
      license: 'BSD-3-Clause',
      detail: 'Dart / Flutter ecosystem packages (pub.dev).',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = SilverTapeTheme.colorsOf(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Privacidade & Reconhecimentos')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: SilverTapeTheme.maxReadingWidth,
          ),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SilverTapeCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 18,
                          color: colors.success,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Dados Não Coletados (Data Not Collected)',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'O SilverTape não coleta, vende nem compartilha dados pessoais, telemetria, analytics ou conteúdo de posts. Toda sumarização acontece localmente no dispositivo.',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'LICENÇAS & MODELOS',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 8),
              SilverTapeCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < _notices.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: colors.border),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _notices[i].name,
                                    style: TextStyle(
                                      color: colors.textPrimary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _notices[i].detail,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            SilverTapePill(
                              label: _notices[i].license,
                              tone: SilverTapePillTone.neutral,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SilverTapeCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sobre & Contato',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Repositório oficial: https://github.com/jeronimofs/silvertape-app\nSuporte e denúncias de conteúdo: abra uma issue no repositório ou contate o mantenedor.',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
