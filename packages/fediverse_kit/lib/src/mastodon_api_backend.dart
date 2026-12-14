// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'fediverse_backend.dart';
import 'fediverse_models.dart';
import 'instance_normalizer.dart';
import 'link_header_parser.dart';
import 'pkce_helper.dart';
import 'rate_limiter.dart';

/// Mastodon-compatible REST API v1/v2 implementation of [FediverseBackend].
class MastodonApiBackend implements FediverseBackend {
  MastodonApiBackend({
    http.Client? httpClient,
    RateLimiter? rateLimiter,
  })  : _client = httpClient ?? http.Client(),
        _rateLimiter = rateLimiter ?? RateLimiter();

  final http.Client _client;
  final RateLimiter _rateLimiter;

  @override
  Future<InstanceInfo> fetchInstanceInfo(Uri baseUrl) async {
    final normalized = InstanceNormalizer.normalizeBaseUrl(baseUrl.toString());
    try {
      final v2 = await _getJsonMap(
        normalized.replace(path: '/api/v2/instance'),
        bucketKey: normalized.host,
      );
      return InstanceInfo.fromV2Json(v2);
    } on FediverseApiException catch (e) {
      if (e.statusCode != 404) rethrow;
      final v1 = await _getJsonMap(
        normalized.replace(path: '/api/v1/instance'),
        bucketKey: normalized.host,
      );
      return InstanceInfo.fromV1Json(v1);
    }
  }

  @override
  Future<NodeInfo?> fetchNodeInfo(Uri baseUrl) async {
    final normalized = InstanceNormalizer.normalizeBaseUrl(baseUrl.toString());
    try {
      final wellKnown = await _getJsonMap(
        normalized.replace(path: '/.well-known/nodeinfo'),
        bucketKey: normalized.host,
      );
      final links = wellKnown['links'];
      if (links is! List) return null;
      for (final entry in links) {
        if (entry is Map<String, dynamic>) {
          final href = entry['href'];
          if (href is String && href.startsWith('https://')) {
            final doc = await _getJsonMap(
              Uri.parse(href),
              bucketKey: normalized.host,
            );
            return NodeInfo.fromJson(doc);
          }
        }
      }
      return null;
    } on FediverseApiException {
      return null;
    }
  }

  @override
  Future<OAuthServerMetadata> discoverOAuthMetadata(Uri baseUrl) async {
    final normalized = InstanceNormalizer.normalizeBaseUrl(baseUrl.toString());
    final fallback = OAuthServerMetadata(
      authorizationEndpoint: normalized.replace(path: '/oauth/authorize'),
      tokenEndpoint: normalized.replace(path: '/oauth/token'),
      revocationEndpoint: normalized.replace(path: '/oauth/revoke'),
      codeChallengeMethodsSupported: const ['S256'],
    );

    try {
      final json = await _getJsonMap(
        normalized.replace(path: '/.well-known/oauth-authorization-server'),
        bucketKey: normalized.host,
      );
      final authStr = json['authorization_endpoint'] as String?;
      final tokenStr = json['token_endpoint'] as String?;
      if (authStr == null || tokenStr == null) return fallback;

      final revokeStr = json['revocation_endpoint'] as String?;
      final methodsRaw = json['code_challenge_methods_supported'];
      final methods = methodsRaw is List
          ? methodsRaw.whereType<String>().toList(growable: false)
          : const <String>[];

      return OAuthServerMetadata(
        authorizationEndpoint: Uri.parse(authStr),
        tokenEndpoint: Uri.parse(tokenStr),
        revocationEndpoint:
            revokeStr != null ? Uri.parse(revokeStr) : fallback.revocationEndpoint,
        codeChallengeMethodsSupported: methods,
      );
    } on FediverseApiException {
      return fallback;
    }
  }

  @override
  Future<OAuthApp> registerApp({
    required Uri baseUrl,
    required String clientName,
    required String redirectUri,
    String scopes = 'read write follow',
    String? website,
  }) async {
    final normalized = InstanceNormalizer.normalizeBaseUrl(baseUrl.toString());
    final json = await _postJsonMap(
      normalized.replace(path: '/api/v1/apps'),
      bucketKey: normalized.host,
      body: <String, dynamic>{
        'client_name': clientName,
        'redirect_uris': redirectUri,
        'scopes': scopes,
        if (website != null) 'website': website,
      },
    );
    return OAuthApp.fromJson(json);
  }

  @override
  Uri buildAuthorizationUrl({
    required OAuthServerMetadata metadata,
    required String clientId,
    required String redirectUri,
    required PkcePair pkce,
    String scopes = 'read write follow',
  }) {
    final params = <String, String>{
      'response_type': 'code',
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'scope': scopes,
      'state': pkce.state,
      if (metadata.supportsPkceS256) ...{
        'code_challenge': pkce.codeChallenge,
        'code_challenge_method': 'S256',
      },
    };
    return metadata.authorizationEndpoint.replace(queryParameters: params);
  }

  @override
  Future<OAuthToken> exchangeCodeForToken({
    required OAuthServerMetadata metadata,
    required String clientId,
    required String clientSecret,
    required String redirectUri,
    required String code,
    required String codeVerifier,
  }) async {
    final json = await _postJsonMap(
      metadata.tokenEndpoint,
      bucketKey: metadata.tokenEndpoint.host,
      body: <String, dynamic>{
        'grant_type': 'authorization_code',
        'client_id': clientId,
        'client_secret': clientSecret,
        'redirect_uri': redirectUri,
        'code': code,
        'code_verifier': codeVerifier,
      },
    );
    return OAuthToken.fromJson(json);
  }

  @override
  Future<void> revokeToken({
    required OAuthServerMetadata metadata,
    required String clientId,
    required String clientSecret,
    required String token,
  }) async {
    final endpoint = metadata.revocationEndpoint;
    if (endpoint == null) return;
    await _postJsonMap(
      endpoint,
      bucketKey: endpoint.host,
      body: <String, dynamic>{
        'client_id': clientId,
        'client_secret': clientSecret,
        'token': token,
      },
    );
  }

  @override
  Future<FediverseAccount> verifyCredentials(AccountContext context) async {
    final json = await _getJsonMap(
      context.serverBaseUrl.replace(path: '/api/v1/accounts/verify_credentials'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return FediverseAccount.fromJson(json);
  }

  @override
  Future<PagedResult<FediverseAccount>> fetchFollowing(
    AccountContext context, {
    Uri? pageUrl,
    int limit = 80,
  }) async {
    final uri = pageUrl ??
        context.serverBaseUrl.replace(
          path: '/api/v1/accounts/${context.accountId}/following',
          queryParameters: {'limit': '$limit'},
        );
    final response = await _send(
      'GET',
      uri,
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    final list = _decodeJsonList(response.body);
    return PagedResult(
      items: list
          .whereType<Map<String, dynamic>>()
          .map(FediverseAccount.fromJson)
          .toList(growable: false),
      links: LinkHeaderParser.parse(_headerIgnoreCase(response.headers, 'link')),
    );
  }

  @override
  Future<PagedResult<FediverseStatus>> fetchHomeTimeline(
    AccountContext context, {
    Uri? pageUrl,
    String? maxId,
    String? sinceId,
    int limit = 40,
  }) async {
    final uri = pageUrl ??
        context.serverBaseUrl.replace(
          path: '/api/v1/timelines/home',
          queryParameters: <String, String>{
            'limit': '$limit',
            if (maxId != null && maxId.isNotEmpty) 'max_id': maxId,
            if (sinceId != null && sinceId.isNotEmpty) 'since_id': sinceId,
          },
        );
    final response = await _send(
      'GET',
      uri,
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    final list = _decodeJsonList(response.body);
    return PagedResult(
      items: list
          .whereType<Map<String, dynamic>>()
          .map(FediverseStatus.fromJson)
          .toList(growable: false),
      links: LinkHeaderParser.parse(_headerIgnoreCase(response.headers, 'link')),
    );
  }

  @override
  Future<PagedResult<FediverseStatus>> fetchAccountStatuses(
    AccountContext context,
    String targetAccountId, {
    Uri? pageUrl,
    String? minId,
    bool excludeReplies = true,
    bool excludeReblogs = true,
    int limit = 40,
  }) async {
    final uri = pageUrl ??
        context.serverBaseUrl.replace(
          path: '/api/v1/accounts/$targetAccountId/statuses',
          queryParameters: <String, String>{
            'limit': '$limit',
            'exclude_replies': '$excludeReplies',
            'exclude_reblogs': '$excludeReblogs',
            if (minId != null && minId.isNotEmpty) 'min_id': minId,
          },
        );
    final response = await _send(
      'GET',
      uri,
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    final list = _decodeJsonList(response.body);
    return PagedResult(
      items: list
          .whereType<Map<String, dynamic>>()
          .map(FediverseStatus.fromJson)
          .toList(growable: false),
      links: LinkHeaderParser.parse(_headerIgnoreCase(response.headers, 'link')),
    );
  }

  @override
  Future<PagedResult<FediverseAccount>> fetchMutes(
    AccountContext context, {
    Uri? pageUrl,
  }) async {
    final uri = pageUrl ?? context.serverBaseUrl.replace(path: '/api/v1/mutes');
    final response = await _send(
      'GET',
      uri,
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    final list = _decodeJsonList(response.body);
    return PagedResult(
      items: list
          .whereType<Map<String, dynamic>>()
          .map(FediverseAccount.fromJson)
          .toList(growable: false),
      links: LinkHeaderParser.parse(_headerIgnoreCase(response.headers, 'link')),
    );
  }

  @override
  Future<List<AccountRelationship>> fetchRelationships(
    AccountContext context,
    List<String> accountIds,
  ) async {
    if (accountIds.isEmpty) return const [];
    final query = accountIds
        .map((id) => 'id[]=${Uri.encodeQueryComponent(id)}')
        .join('&');
    final uri = Uri.parse(
      '${context.serverBaseUrl}/api/v1/accounts/relationships?$query',
    );
    final response = await _send(
      'GET',
      uri,
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return _decodeJsonList(response.body)
        .whereType<Map<String, dynamic>>()
        .map(AccountRelationship.fromJson)
        .toList(growable: false);
  }

  @override
  Future<StatusContext> fetchStatusContext(
    AccountContext context,
    String statusId,
  ) async {
    final json = await _getJsonMap(
      context.serverBaseUrl.replace(path: '/api/v1/statuses/$statusId/context'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return StatusContext.fromJson(json);
  }

  @override
  Future<FediverseStatus> createStatus(
    AccountContext context,
    CreateStatusRequest request,
  ) async {
    final json = await _postJsonMap(
      context.serverBaseUrl.replace(path: '/api/v1/statuses'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
      extraHeaders: {'Idempotency-Key': request.idempotencyKey},
      body: request.toJson(),
    );
    return FediverseStatus.fromJson(json);
  }

  @override
  Future<FediverseStatus> favouriteStatus(
    AccountContext context,
    String statusId,
  ) async {
    final json = await _postJsonMap(
      context.serverBaseUrl
          .replace(path: '/api/v1/statuses/$statusId/favourite'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return FediverseStatus.fromJson(json);
  }

  @override
  Future<FediverseStatus> unfavouriteStatus(
    AccountContext context,
    String statusId,
  ) async {
    final json = await _postJsonMap(
      context.serverBaseUrl
          .replace(path: '/api/v1/statuses/$statusId/unfavourite'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return FediverseStatus.fromJson(json);
  }

  @override
  Future<FediverseStatus> reblogStatus(
    AccountContext context,
    String statusId, {
    String visibility = 'public',
  }) async {
    final json = await _postJsonMap(
      context.serverBaseUrl.replace(path: '/api/v1/statuses/$statusId/reblog'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
      body: {'visibility': visibility},
    );
    return FediverseStatus.fromJson(json);
  }

  @override
  Future<FediverseStatus> unreblogStatus(
    AccountContext context,
    String statusId,
  ) async {
    final json = await _postJsonMap(
      context.serverBaseUrl
          .replace(path: '/api/v1/statuses/$statusId/unreblog'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return FediverseStatus.fromJson(json);
  }

  @override
  Future<FediverseStatus> bookmarkStatus(
    AccountContext context,
    String statusId,
  ) async {
    final json = await _postJsonMap(
      context.serverBaseUrl.replace(path: '/api/v1/statuses/$statusId/bookmark'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return FediverseStatus.fromJson(json);
  }

  @override
  Future<FediverseStatus> unbookmarkStatus(
    AccountContext context,
    String statusId,
  ) async {
    final json = await _postJsonMap(
      context.serverBaseUrl
          .replace(path: '/api/v1/statuses/$statusId/unbookmark'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return FediverseStatus.fromJson(json);
  }

  @override
  Future<void> deleteStatus(AccountContext context, String statusId) async {
    await _send(
      'DELETE',
      context.serverBaseUrl.replace(path: '/api/v1/statuses/$statusId'),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
  }

  @override
  Future<SearchResults> search(
    AccountContext context,
    String query, {
    bool resolve = false,
  }) async {
    final json = await _getJsonMap(
      context.serverBaseUrl.replace(
        path: '/api/v2/search',
        queryParameters: {
          'q': query,
          if (resolve) 'resolve': 'true',
        },
      ),
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    return SearchResults.fromJson(json);
  }

  @override
  Future<PagedResult<FediverseNotification>> fetchNotifications(
    AccountContext context, {
    Uri? pageUrl,
    int limit = 40,
  }) async {
    final uri = pageUrl ??
        context.serverBaseUrl.replace(
          path: '/api/v1/notifications',
          queryParameters: {'limit': '$limit'},
        );
    final response = await _send(
      'GET',
      uri,
      bucketKey: context.accountKey,
      accessToken: context.accessToken,
    );
    final list = _decodeJsonList(response.body);
    return PagedResult(
      items: list
          .whereType<Map<String, dynamic>>()
          .map(FediverseNotification.fromJson)
          .toList(growable: false),
      links: LinkHeaderParser.parse(_headerIgnoreCase(response.headers, 'link')),
    );
  }

  @override
  Future<Uri?> resolveWebFingerProfileUrl(String handle) async {
    final normalized = InstanceNormalizer.normalizeHandle(handle);
    final domain = normalized.split('@').last;
    final uri = Uri(
      scheme: 'https',
      host: domain,
      path: '/.well-known/webfinger',
      queryParameters: {'resource': 'acct:$normalized'},
    );
    try {
      final json = await _getJsonMap(uri, bucketKey: domain);
      final links = json['links'];
      if (links is! List) return null;
      for (final entry in links) {
        if (entry is Map<String, dynamic> &&
            entry['rel'] == 'self' &&
            entry['href'] is String) {
          return Uri.tryParse(entry['href'] as String);
        }
      }
      return null;
    } on FediverseApiException {
      return null;
    }
  }

  Future<Map<String, dynamic>> _getJsonMap(
    Uri uri, {
    required String bucketKey,
    String? accessToken,
  }) async {
    final response = await _send(
      'GET',
      uri,
      bucketKey: bucketKey,
      accessToken: accessToken,
    );
    if (response.body.trim().isEmpty) return const {};
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    throw const FediverseApiException(
      statusCode: 502,
      message: 'Expected JSON object from server.',
    );
  }

  Future<Map<String, dynamic>> _postJsonMap(
    Uri uri, {
    required String bucketKey,
    String? accessToken,
    Map<String, String>? extraHeaders,
    Map<String, dynamic>? body,
  }) async {
    final response = await _send(
      'POST',
      uri,
      bucketKey: bucketKey,
      accessToken: accessToken,
      extraHeaders: extraHeaders,
      body: body != null ? jsonEncode(body) : null,
    );
    if (response.body.trim().isEmpty) return const {};
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    return const {};
  }

  Future<http.Response> _send(
    String method,
    Uri uri, {
    required String bucketKey,
    String? accessToken,
    Map<String, String>? extraHeaders,
    String? body,
  }) async {
    if (uri.scheme.toLowerCase() != 'https') {
      throw const FediverseApiException(
        statusCode: 0,
        message: 'Refusing non-HTTPS request.',
      );
    }

    return _rateLimiter.schedule(bucketKey, () async {
      final request = http.Request(method, uri);
      request.headers['Accept'] = 'application/json';
      if (accessToken != null && accessToken.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $accessToken';
      }
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.body = body;
      }
      if (extraHeaders != null) {
        request.headers.addAll(extraHeaders);
      }

      final streamed = await _client.send(request);
      final response = await http.Response.fromStream(streamed);
      _rateLimiter.recordHeaders(bucketKey, response.headers);

      if (response.statusCode == 429) {
        throw RateLimitHitException(
          retryAfter: _rateLimiter.parseRetryDelay(response.headers),
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw _parseApiError(response.statusCode, response.body);
      }

      return response;
    });
  }

  List<Object?> _decodeJsonList(String body) {
    if (body.trim().isEmpty) return const [];
    final decoded = jsonDecode(body);
    if (decoded is List<Object?>) return decoded;
    return const [];
  }

  FediverseApiException _parseApiError(int statusCode, String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'] as String? ?? 'HTTP $statusCode';
        final desc = decoded['error_description'] as String?;
        return FediverseApiException(
          statusCode: statusCode,
          message: error,
          errorDescription: desc,
        );
      }
    } catch (_) {
      // Fall through to generic status message.
    }
    return FediverseApiException(
      statusCode: statusCode,
      message: 'HTTP $statusCode',
    );
  }

  String? _headerIgnoreCase(Map<String, String> headers, String name) {
    final target = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == target) return entry.value;
    }
    return null;
  }
}
