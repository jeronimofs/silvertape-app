// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'fediverse_models.dart';
import 'pkce_helper.dart';

/// Protocol-agnostic fediverse backend abstraction (§2).
abstract interface class FediverseBackend {
  Future<InstanceInfo> fetchInstanceInfo(Uri baseUrl);

  Future<NodeInfo?> fetchNodeInfo(Uri baseUrl);

  Future<OAuthServerMetadata> discoverOAuthMetadata(Uri baseUrl);

  Future<OAuthApp> registerApp({
    required Uri baseUrl,
    required String clientName,
    required String redirectUri,
    String scopes = 'read write follow',
    String? website,
  });

  Uri buildAuthorizationUrl({
    required OAuthServerMetadata metadata,
    required String clientId,
    required String redirectUri,
    required PkcePair pkce,
    String scopes = 'read write follow',
  });

  Future<OAuthToken> exchangeCodeForToken({
    required OAuthServerMetadata metadata,
    required String clientId,
    required String clientSecret,
    required String redirectUri,
    required String code,
    required String codeVerifier,
  });

  Future<void> revokeToken({
    required OAuthServerMetadata metadata,
    required String clientId,
    required String clientSecret,
    required String token,
  });

  Future<FediverseAccount> verifyCredentials(AccountContext context);

  Future<PagedResult<FediverseAccount>> fetchFollowing(
    AccountContext context, {
    Uri? pageUrl,
    int limit = 80,
  });

  Future<PagedResult<FediverseStatus>> fetchHomeTimeline(
    AccountContext context, {
    Uri? pageUrl,
    String? maxId,
    String? sinceId,
    int limit = 40,
  });

  Future<PagedResult<FediverseStatus>> fetchAccountStatuses(
    AccountContext context,
    String targetAccountId, {
    Uri? pageUrl,
    String? minId,
    bool excludeReplies = true,
    bool excludeReblogs = true,
    int limit = 40,
  });

  Future<PagedResult<FediverseAccount>> fetchMutes(
    AccountContext context, {
    Uri? pageUrl,
  });

  Future<List<AccountRelationship>> fetchRelationships(
    AccountContext context,
    List<String> accountIds,
  );

  Future<StatusContext> fetchStatusContext(
    AccountContext context,
    String statusId,
  );

  Future<FediverseStatus> createStatus(
    AccountContext context,
    CreateStatusRequest request,
  );

  Future<FediverseStatus> favouriteStatus(
    AccountContext context,
    String statusId,
  );

  Future<FediverseStatus> unfavouriteStatus(
    AccountContext context,
    String statusId,
  );

  Future<FediverseStatus> reblogStatus(
    AccountContext context,
    String statusId, {
    String visibility = 'public',
  });

  Future<FediverseStatus> unreblogStatus(
    AccountContext context,
    String statusId,
  );

  Future<FediverseStatus> bookmarkStatus(
    AccountContext context,
    String statusId,
  );

  Future<FediverseStatus> unbookmarkStatus(
    AccountContext context,
    String statusId,
  );

  Future<void> deleteStatus(AccountContext context, String statusId);

  Future<SearchResults> search(
    AccountContext context,
    String query, {
    bool resolve = false,
  });

  Future<PagedResult<FediverseNotification>> fetchNotifications(
    AccountContext context, {
    Uri? pageUrl,
    int limit = 40,
  });

  Future<Uri?> resolveWebFingerProfileUrl(String handle);
}
