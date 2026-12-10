// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:convert';

import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('InstanceNormalizer', () {
    test('normalises handles, URLs, and uppercase hosts', () {
      expect(
        InstanceNormalizer.normalizeBaseUrl('@alice@Mastodon.Social/').toString(),
        'https://mastodon.social',
      );
      expect(
        InstanceNormalizer.normalizeBaseUrl('https://bolha.one/about').toString(),
        'https://bolha.one',
      );
      expect(
        InstanceNormalizer.normalizeHandle('@Alice@Mastodon.Social'),
        'alice@mastodon.social'.replaceFirst('a', 'A'),
      );
    });

    test('rejects cleartext http:// and invalid inputs', () {
      expect(
        () => InstanceNormalizer.normalizeBaseUrl('http://mastodon.social'),
        throwsFormatException,
      );
      expect(
        () => InstanceNormalizer.normalizeBaseUrl('   '),
        throwsFormatException,
      );
    });
  });

  group('PkceHelper', () {
    test('matches RFC 7636 Appendix B S256 vector', () {
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      expect(
        PkceHelper.codeChallengeS256(verifier),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('generates non-empty verifier, challenge, and state', () {
      final pair = PkceHelper.generate();
      expect(pair.codeVerifier.length, greaterThanOrEqualTo(43));
      expect(pair.codeChallenge, isNot(contains('=')));
      expect(pair.state, isNotEmpty);
    });
  });

  group('LinkHeaderParser', () {
    test('extracts next and prev URLs', () {
      const header =
          '<https://mastodon.social/api/v1/accounts/1/following?max_id=10>; rel="next", '
          '<https://mastodon.social/api/v1/accounts/1/following?since_id=20>; rel="prev"';
      final links = LinkHeaderParser.parse(header);
      expect(
        links.next.toString(),
        'https://mastodon.social/api/v1/accounts/1/following?max_id=10',
      );
      expect(
        links.prev.toString(),
        'https://mastodon.social/api/v1/accounts/1/following?since_id=20',
      );
    });

    test('handles null or empty header', () {
      expect(LinkHeaderParser.parse(null).next, isNull);
      expect(LinkHeaderParser.parse('').prev, isNull);
    });
  });

  group('RateLimiter', () {
    test('backs off and retries on HTTP 429', () async {
      final sleeps = <Duration>[];
      final limiter = RateLimiter(
        sleeper: (d) async => sleeps.add(d),
      );

      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        if (calls == 1) {
          return http.Response(
            '{"error":"Too many requests"}',
            429,
            headers: {'retry-after': '3'},
          );
        }
        return http.Response(
          '{"domain":"mastodon.social","title":"Mastodon"}',
          200,
        );
      });

      final backend = MastodonApiBackend(
        httpClient: client,
        rateLimiter: limiter,
      );
      final info = await backend.fetchInstanceInfo(
        Uri.parse('https://mastodon.social'),
      );

      expect(calls, 2);
      expect(sleeps, [const Duration(seconds: 3)]);
      expect(info.domain, 'mastodon.social');
    });
  });

  group('MastodonApiBackend', () {
    test('falls back to /api/v1/instance when v2 returns 404', () async {
      final client = MockClient((request) async {
        if (request.url.path == '/api/v2/instance') {
          return http.Response('{"error":"Not found"}', 404);
        }
        if (request.url.path == '/api/v1/instance') {
          return http.Response(
            jsonEncode({
              'uri': 'pleroma.example',
              'title': 'Pleroma',
              'version': '2.6.0',
              'max_toot_chars': 5000,
            }),
            200,
          );
        }
        return http.Response('Unexpected', 500);
      });

      final backend = MastodonApiBackend(httpClient: client);
      final info = await backend.fetchInstanceInfo(
        Uri.parse('https://pleroma.example'),
      );
      expect(info.domain, 'pleroma.example');
      expect(info.maxCharacters, 5000);
    });

    test('OAuth discovery, PKCE URL, token exchange, and revocation', () async {
      String? revokedToken;
      final client = MockClient((request) async {
        if (request.url.path == '/.well-known/oauth-authorization-server') {
          return http.Response(
            jsonEncode({
              'authorization_endpoint': 'https://example.social/oauth/authorize',
              'token_endpoint': 'https://example.social/oauth/token',
              'revocation_endpoint': 'https://example.social/oauth/revoke',
              'code_challenge_methods_supported': ['S256'],
            }),
            200,
          );
        }
        if (request.url.path == '/oauth/token') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['code_verifier'], 'verifier123');
          return http.Response(
            jsonEncode({
              'access_token': 'tok_abc',
              'token_type': 'Bearer',
              'scope': 'read write',
            }),
            200,
          );
        }
        if (request.url.path == '/oauth/revoke') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          revokedToken = body['token'] as String?;
          return http.Response('{}', 200);
        }
        return http.Response('Not found', 404);
      });

      final backend = MastodonApiBackend(httpClient: client);
      final metadata = await backend.discoverOAuthMetadata(
        Uri.parse('https://example.social'),
      );
      expect(metadata.supportsPkceS256, isTrue);

      final pkce = PkceHelper.generate();
      final authUrl = backend.buildAuthorizationUrl(
        metadata: metadata,
        clientId: 'cid',
        redirectUri: 'silvertape://oauth',
        pkce: pkce,
      );
      expect(authUrl.queryParameters['code_challenge_method'], 'S256');
      expect(authUrl.queryParameters['state'], pkce.state);

      final token = await backend.exchangeCodeForToken(
        metadata: metadata,
        clientId: 'cid',
        clientSecret: 'csec',
        redirectUri: 'silvertape://oauth',
        code: 'code123',
        codeVerifier: 'verifier123',
      );
      expect(token.accessToken, 'tok_abc');

      await backend.revokeToken(
        metadata: metadata,
        clientId: 'cid',
        clientSecret: 'csec',
        token: token.accessToken,
      );
      expect(revokedToken, 'tok_abc');
    });

    test('paginates following list via Link header and decodes tolerantly', () async {
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer tok_1');
        if (request.url.queryParameters['max_id'] == null) {
          return http.Response(
            jsonEncode([
              {
                'id': '10',
                'username': 'alice',
                'acct': 'alice',
                'display_name': 'Alice',
                'unknown_extra_field': 123,
              },
            ]),
            200,
            headers: {
              'link':
                  '<https://example.social/api/v1/accounts/1/following?max_id=10>; rel="next"',
            },
          );
        }
        return http.Response(
          jsonEncode([
            {
              'id': '11',
              'username': 'bob',
              'acct': 'bob@other.social',
              'display_name': 'Bob',
              'note': '<p>No AI</p>',
            },
          ]),
          200,
        );
      });

      final backend = MastodonApiBackend(httpClient: client);
      final ctx = AccountContext(
        serverBaseUrl: Uri.parse('https://example.social'),
        accountId: '1',
        accessToken: 'tok_1',
      );

      final page1 = await backend.fetchFollowing(ctx);
      expect(page1.items.single.username, 'alice');
      expect(page1.links.next, isNotNull);

      final page2 = await backend.fetchFollowing(ctx, pageUrl: page1.links.next);
      expect(page2.items.single.acct, 'bob@other.social');
      expect(page2.links.next, isNull);
    });

    test('sends Idempotency-Key on createStatus and surfaces 401 errors', () async {
      String? capturedKey;
      final client = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/v1/statuses') {
          capturedKey = request.headers['Idempotency-Key'];
          return http.Response(
            jsonEncode({
              'id': '99',
              'uri': 'https://example.social/statuses/99',
              'created_at': '2026-12-10T12:00:00.123Z',
              'content': '<p>Hello</p>',
              'account': {'id': '1', 'username': 'me', 'acct': 'me'},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'error': 'invalid_token',
            'error_description': 'The access token is invalid',
          }),
          401,
        );
      });

      final backend = MastodonApiBackend(httpClient: client);
      final ctx = AccountContext(
        serverBaseUrl: Uri.parse('https://example.social'),
        accountId: '1',
        accessToken: 'tok_1',
      );

      final created = await backend.createStatus(
        ctx,
        const CreateStatusRequest(
          status: 'Hello',
          idempotencyKey: 'idem-key-1',
        ),
      );
      expect(capturedKey, 'idem-key-1');
      expect(created.id, '99');

      await expectLater(
        () => backend.verifyCredentials(ctx),
        throwsA(
          isA<FediverseApiException>()
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
              .having((e) => e.message, 'message', 'invalid_token'),
        ),
      );
    });
  });
}
