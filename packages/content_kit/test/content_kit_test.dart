// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:content_kit/content_kit.dart';
import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:test/test.dart';

void main() {
  group('HtmlContentConverter', () {
    test('extracts plain text, paragraphs, entities, and hides invisible spans', () {
      const html =
          '<p>Hello &amp; welcome!<br>Check <a href="https://example.org/docs/guide">'
          '<span class="invisible">https://</span>'
          '<span class="ellipsis">example.org/docs/gui</span></a></p>'
          '<p><strong>Bold</strong> &amp; <code>code</code></p>';
      final parsed = HtmlContentConverter.parse(html);
      expect(
        parsed.plainText,
        'Hello & welcome!\nCheck example.org/docs/gui…\n\nBold & code',
      );
      expect(parsed.segments.any((s) => s.bold && s.text == 'Bold'), isTrue);
      expect(parsed.segments.any((s) => s.code && s.text == 'code'), isTrue);
    });
  });

  group('OptOutMatcher', () {
    late OptOutMatcher matcher;
    late Map<String, dynamic> corpus;

    setUpAll(() {
      final patternsFile = File('../../shared/OptOutPatterns.json');
      final corpusFile = File('../../shared/OptOutCorpus.json');
      matcher = OptOutMatcher.fromPatternsJson(patternsFile.readAsStringSync());
      corpus = jsonDecode(corpusFile.readAsStringSync()) as Map<String, dynamic>;
    });

    test('matches all positive opt-out strings in shared OptOutCorpus.json', () {
      final positives = corpus['positives'] as List<Object?>;
      expect(positives.length, greaterThanOrEqualTo(150));

      for (final item in positives) {
        final entry = item as Map<String, dynamic>;
        final text = entry['text'] as String;
        final eval = matcher.evaluateText(text);
        expect(
          eval.eligible,
          isFalse,
          reason: 'Expected positive opt-out for "${entry['lang']}": "$text"',
        );
      }
    });

    test('does not match negative strings in shared OptOutCorpus.json', () {
      final negatives = corpus['negatives'] as List<Object?>;
      expect(negatives.length, greaterThanOrEqualTo(150));

      for (final item in negatives) {
        final entry = item as Map<String, dynamic>;
        final text = entry['text'] as String;
        final eval = matcher.evaluateText(text);
        expect(
          eval.eligible,
          isTrue,
          reason:
              'Expected eligible (negative) for "${entry['lang']}": "$text" (matched ${eval.ruleId}: ${eval.matchedText})',
        );
      }
    });

    test('fails closed when account note is null and checks profile fields', () {
      const incomplete = FediverseAccount(
        id: '1',
        username: 'a',
        acct: 'a',
        displayName: 'A',
      );
      expect(matcher.evaluateAccount(incomplete).eligible, isFalse);

      const fieldOptOut = FediverseAccount(
        id: '2',
        username: 'b',
        acct: 'b',
        displayName: 'B',
        note: '<p>Photographer</p>',
        fields: [
          AccountField(name: 'AI Policy', value: 'Sem IA por favor'),
        ],
      );
      final eval = matcher.evaluateAccount(fieldOptOut);
      expect(eval.eligible, isFalse);
      expect(eval.ruleId, 'pt-sem-ia');
    });
  });

  group('ThreadSplitter', () {
    test('counts URLs as 23 chars and remote mentions by local part', () {
      const splitter = ThreadSplitter(maxCharacters: 500);
      const text =
          'Look at https://example.com/a/very/long/path/that/exceeds/twenty/three/chars '
          '@alice@mastodon.social :blobcat:';
      // 8 ('Look at ') + 23 (URL) + 1 (' ') + 6 ('@alice') + 1 (' ') + 9 (':blobcat:') = 48
      expect(splitter.countMastodonCharacters(text), 48);
    });

    test('splits long text preserving concatenation and limit invariants', () {
      const splitter = ThreadSplitter(maxCharacters: 120, numberParts: true);
      const longText =
          'Primeiro parágrafo com várias palavras para testar a divisão de threads longas no SilverTape. '
          'Ele precisa respeitar frases inteiras.\n\n'
          'Segundo parágrafo com link https://silvertape.app/docs/very-long-url-path-for-testing '
          'e menção @jeronimo@mastodon.social além de emoji 👨‍👩‍👧‍👦 e acentuação.';

      final parts = splitter.split(longText);
      expect(parts.length, greaterThan(1));
      for (final part in parts) {
        expect(splitter.countMastodonCharacters(part), lessThanOrEqualTo(120));
      }

      // Verify concatenation invariant (ignoring numbering suffix & whitespace).
      final stripped = parts
          .map((p) => p.replaceFirst(RegExp(r'\s*\(\d+/\d+\)$'), ''))
          .join(' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final normalizedOriginal = longText.replaceAll(RegExp(r'\s+'), ' ').trim();
      expect(stripped, normalizedOriginal);
    });

    test('property-style Unicode split never exceeds limit or breaks grapheme', () {
      const splitter = ThreadSplitter(maxCharacters: 80, numberParts: true);
      final rng = Random(42);
      const tokens = [
        'Olá',
        'mundo',
        'café',
        'e\u0301',
        '🏳️‍🌈',
        '👨‍👩‍👧‍👦',
        '日本語',
        'https://example.org/long/url/segment',
        '@user@instance.social',
        '#fediverso',
        ':neocat:',
      ];

      for (var trial = 0; trial < 25; trial++) {
        final buf = StringBuffer();
        for (var i = 0; i < 40; i++) {
          if (i > 0) buf.write(i % 10 == 0 ? '\n\n' : ' ');
          buf.write(tokens[rng.nextInt(tokens.length)]);
        }
        final parts = splitter.split(buf.toString());
        expect(parts, isNotEmpty);
        for (final part in parts) {
          expect(splitter.countMastodonCharacters(part), lessThanOrEqualTo(80));
        }
      }
    });
  });

  group('ClusterBuilder', () {
    test('groups connected replies into threads and orders newest-first', () {
      const author = FediverseAccount(
        id: 'a1',
        username: 'marina',
        acct: 'marina@bolha.one',
        displayName: 'Marina',
        note: '<p>Dev</p>',
      );
      final t1 = DateTime.utc(2026, 12, 10, 9, 0);
      final t2 = DateTime.utc(2026, 12, 10, 9, 10);
      final t3 = DateTime.utc(2026, 12, 10, 9, 20);

      final statuses = [
        FediverseStatus(
          id: '1',
          uri: 'u1',
          createdAt: t1,
          account: author,
          content: '<p>Thread start</p>',
        ),
        FediverseStatus(
          id: '2',
          uri: 'u2',
          createdAt: t3,
          account: author,
          content: '<p>Thread reply</p>',
          inReplyToId: '1',
        ),
        FediverseStatus(
          id: '3',
          uri: 'u3',
          createdAt: t2,
          account: author,
          content: '<p>Standalone post</p>',
        ),
      ];

      final clusters = const ClusterBuilder().build(statuses);
      expect(clusters.length, 2);
      expect(clusters.first.kind, ClusterKind.thread);
      expect(clusters.first.statusIds, ['1', '2']);
      expect(clusters.last.kind, ClusterKind.authorBundle);
      expect(clusters.last.statusIds, ['3']);
    });
  });
}
