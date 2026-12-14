// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'link_header_parser.dart';

/// Explicit per-account context passed to every backend call (§11).
class AccountContext {
  const AccountContext({
    required this.serverBaseUrl,
    required this.accountId,
    required this.accessToken,
  });

  final Uri serverBaseUrl;
  final String accountId;
  final String accessToken;

  String get accountKey => '${serverBaseUrl.host}::$accountId';
}

/// Paginated response carrying RFC 8288 `Link` header targets.
class PagedResult<T> {
  const PagedResult({
    required this.items,
    this.links = const PageLinks(),
  });

  final List<T> items;
  final PageLinks links;
}

/// Error surfaced from a Mastodon-compatible server (RFC 9457 / Mastodon JSON).
class FediverseApiException implements Exception {
  const FediverseApiException({
    required this.statusCode,
    required this.message,
    this.errorDescription,
  });

  final int statusCode;
  final String message;
  final String? errorDescription;

  bool get isUnauthorized => statusCode == 401;
  bool get isRateLimited => statusCode == 429;

  @override
  String toString() {
    if (errorDescription != null && errorDescription!.isNotEmpty) {
      return 'FediverseApiException($statusCode): $message — $errorDescription';
    }
    return 'FediverseApiException($statusCode): $message';
  }
}

class OAuthServerMetadata {
  const OAuthServerMetadata({
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    this.revocationEndpoint,
    this.codeChallengeMethodsSupported = const [],
  });

  final Uri authorizationEndpoint;
  final Uri tokenEndpoint;
  final Uri? revocationEndpoint;
  final List<String> codeChallengeMethodsSupported;

  bool get supportsPkceS256 => codeChallengeMethodsSupported.contains('S256');
}

class OAuthApp {
  const OAuthApp({
    required this.clientId,
    required this.clientSecret,
    this.redirectUri,
  });

  final String clientId;
  final String clientSecret;
  final String? redirectUri;

  factory OAuthApp.fromJson(Map<String, dynamic> json) {
    return OAuthApp(
      clientId: _asString(json['client_id']) ?? '',
      clientSecret: _asString(json['client_secret']) ?? '',
      redirectUri: _asString(json['redirect_uri']),
    );
  }
}

class OAuthToken {
  const OAuthToken({
    required this.accessToken,
    this.tokenType = 'Bearer',
    this.scope = '',
    this.createdAt,
  });

  final String accessToken;
  final String tokenType;
  final String scope;
  final int? createdAt;

  factory OAuthToken.fromJson(Map<String, dynamic> json) {
    return OAuthToken(
      accessToken: _asString(json['access_token']) ?? '',
      tokenType: _asString(json['token_type']) ?? 'Bearer',
      scope: _asString(json['scope']) ?? '',
      createdAt: _asInt(json['created_at']),
    );
  }
}

class InstanceInfo {
  const InstanceInfo({
    required this.domain,
    required this.title,
    required this.version,
    this.maxCharacters = 500,
    this.maxMediaAttachments = 4,
    this.charactersReservedPerUrl = 23,
    this.maxPollOptions = 4,
    this.supportsQuotes = false,
  });

  final String domain;
  final String title;
  final String version;
  final int maxCharacters;
  final int maxMediaAttachments;
  final int charactersReservedPerUrl;
  final int maxPollOptions;
  final bool supportsQuotes;

  factory InstanceInfo.fromV2Json(Map<String, dynamic> json) {
    final config = _asMap(json['configuration']);
    final statuses = _asMap(config?['statuses']);
    final media = _asMap(config?['media_attachments']);
    final polls = _asMap(config?['polls']);

    return InstanceInfo(
      domain: _asString(json['domain']) ?? '',
      title: _asString(json['title']) ?? '',
      version: _asString(json['version']) ?? '',
      maxCharacters: _asInt(statuses?['max_characters']) ?? 500,
      maxMediaAttachments: _asInt(statuses?['max_media_attachments']) ??
          _asInt(media?['max_media_attachments']) ??
          4,
      charactersReservedPerUrl:
          _asInt(statuses?['characters_reserved_per_url']) ?? 23,
      maxPollOptions: _asInt(polls?['max_options']) ?? 4,
      supportsQuotes: _asBool(config?['quotes']?['supported']) ?? false,
    );
  }

  factory InstanceInfo.fromV1Json(Map<String, dynamic> json) {
    final config = _asMap(json['configuration']);
    final statuses = _asMap(config?['statuses']);
    final polls = _asMap(config?['polls']);

    return InstanceInfo(
      domain: _asString(json['uri']) ?? '',
      title: _asString(json['title']) ?? '',
      version: _asString(json['version']) ?? '',
      maxCharacters: _asInt(statuses?['max_characters']) ??
          _asInt(json['max_toot_chars']) ??
          500,
      maxMediaAttachments: _asInt(statuses?['max_media_attachments']) ?? 4,
      charactersReservedPerUrl:
          _asInt(statuses?['characters_reserved_per_url']) ?? 23,
      maxPollOptions: _asInt(polls?['max_options']) ?? 4,
    );
  }
}

class NodeInfo {
  const NodeInfo({
    required this.softwareName,
    this.softwareVersion,
  });

  final String softwareName;
  final String? softwareVersion;

  factory NodeInfo.fromJson(Map<String, dynamic> json) {
    final software = _asMap(json['software']);
    return NodeInfo(
      softwareName: (_asString(software?['name']) ?? 'unknown').toLowerCase(),
      softwareVersion: _asString(software?['version']),
    );
  }
}

class AccountField {
  const AccountField({
    required this.name,
    required this.value,
    this.verifiedAt,
  });

  final String name;
  final String value;
  final DateTime? verifiedAt;

  factory AccountField.fromJson(Map<String, dynamic> json) {
    return AccountField(
      name: _asString(json['name']) ?? '',
      value: _asString(json['value']) ?? '',
      verifiedAt: _asDateTime(json['verified_at']),
    );
  }
}

class FediverseAccount {
  const FediverseAccount({
    required this.id,
    required this.username,
    required this.acct,
    required this.displayName,
    this.note,
    this.url,
    this.avatar,
    this.header,
    this.fields = const [],
    this.bot = false,
    this.locked = false,
    this.moved = false,
    this.suspended = false,
    this.limited = false,
    this.followersCount = 0,
    this.followingCount = 0,
    this.statusesCount = 0,
  });

  final String id;
  final String username;
  final String acct;
  final String displayName;
  final String? note;
  final String? url;
  final String? avatar;
  final String? header;
  final List<AccountField> fields;
  final bool bot;
  final bool locked;
  final bool moved;
  final bool suspended;
  final bool limited;
  final int followersCount;
  final int followingCount;
  final int statusesCount;

  factory FediverseAccount.fromJson(Map<String, dynamic> json) {
    final rawFields = _asList(json['fields']);
    return FediverseAccount(
      id: _asString(json['id']) ?? '',
      username: _asString(json['username']) ?? '',
      acct: _asString(json['acct']) ?? '',
      displayName: _asString(json['display_name']) ?? '',
      note: _asString(json['note']),
      url: _asString(json['url']),
      avatar: _asString(json['avatar']),
      header: _asString(json['header']),
      fields: rawFields
              .map((e) => _asMap(e))
              .whereType<Map<String, dynamic>>()
              .map(AccountField.fromJson)
              .toList(growable: false),
      bot: _asBool(json['bot']) ?? false,
      locked: _asBool(json['locked']) ?? false,
      moved: json['moved'] != null,
      suspended: _asBool(json['suspended']) ?? false,
      limited: _asBool(json['limited']) ?? false,
      followersCount: _asInt(json['followers_count']) ?? 0,
      followingCount: _asInt(json['following_count']) ?? 0,
      statusesCount: _asInt(json['statuses_count']) ?? 0,
    );
  }
}

class CustomEmoji {
  const CustomEmoji({
    required this.shortcode,
    required this.url,
    this.staticUrl,
  });

  final String shortcode;
  final String url;
  final String? staticUrl;

  factory CustomEmoji.fromJson(Map<String, dynamic> json) {
    return CustomEmoji(
      shortcode: _asString(json['shortcode']) ?? '',
      url: _asString(json['url']) ?? '',
      staticUrl: _asString(json['static_url']),
    );
  }
}

class PreviewCard {
  const PreviewCard({
    required this.url,
    required this.title,
    this.description = '',
    this.type = 'link',
    this.image,
    this.providerName,
  });

  final String url;
  final String title;
  final String description;
  final String type;
  final String? image;
  final String? providerName;

  factory PreviewCard.fromJson(Map<String, dynamic> json) {
    return PreviewCard(
      url: _asString(json['url']) ?? '',
      title: _asString(json['title']) ?? '',
      description: _asString(json['description']) ?? '',
      type: _asString(json['type']) ?? 'link',
      image: _asString(json['image']),
      providerName: _asString(json['provider_name']),
    );
  }
}

class MediaAttachment {
  const MediaAttachment({
    required this.id,
    required this.type,
    this.url,
    this.previewUrl,
    this.description,
  });

  final String id;
  final String type;
  final String? url;
  final String? previewUrl;
  final String? description;

  factory MediaAttachment.fromJson(Map<String, dynamic> json) {
    return MediaAttachment(
      id: _asString(json['id']) ?? '',
      type: _asString(json['type']) ?? 'unknown',
      url: _asString(json['url']),
      previewUrl: _asString(json['preview_url']),
      description: _asString(json['description']),
    );
  }
}

class PollOption {
  const PollOption({required this.title, this.votesCount});

  final String title;
  final int? votesCount;

  factory PollOption.fromJson(Map<String, dynamic> json) {
    return PollOption(
      title: _asString(json['title']) ?? '',
      votesCount: _asInt(json['votes_count']),
    );
  }
}

class Poll {
  const Poll({
    required this.id,
    this.expiresAt,
    this.expired = false,
    this.multiple = false,
    this.votesCount = 0,
    this.voted = false,
    this.options = const [],
  });

  final String id;
  final DateTime? expiresAt;
  final bool expired;
  final bool multiple;
  final int votesCount;
  final bool voted;
  final List<PollOption> options;

  factory Poll.fromJson(Map<String, dynamic> json) {
    return Poll(
      id: _asString(json['id']) ?? '',
      expiresAt: _asDateTime(json['expires_at']),
      expired: _asBool(json['expired']) ?? false,
      multiple: _asBool(json['multiple']) ?? false,
      votesCount: _asInt(json['votes_count']) ?? 0,
      voted: _asBool(json['voted']) ?? false,
      options: _asList(json['options'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(PollOption.fromJson)
          .toList(growable: false),
    );
  }
}

class FilterResult {
  const FilterResult({
    required this.title,
    required this.filterAction,
  });

  final String title;
  final String filterAction;

  factory FilterResult.fromJson(Map<String, dynamic> json) {
    final filter = _asMap(json['filter']);
    return FilterResult(
      title: _asString(filter?['title']) ?? '',
      filterAction: _asString(filter?['filter_action']) ?? 'warn',
    );
  }
}

class FediverseStatus {
  const FediverseStatus({
    required this.id,
    required this.uri,
    required this.createdAt,
    required this.account,
    required this.content,
    this.url,
    this.spoilerText = '',
    this.sensitive = false,
    this.visibility = 'public',
    this.inReplyToId,
    this.inReplyToAccountId,
    this.reblog,
    this.mediaAttachments = const [],
    this.poll,
    this.card,
    this.emojis = const [],
    this.filtered = const [],
    this.favouritesCount = 0,
    this.reblogsCount = 0,
    this.repliesCount = 0,
    this.favourited = false,
    this.reblogged = false,
    this.bookmarked = false,
    this.language,
    this.editedAt,
  });

  final String id;
  final String uri;
  final DateTime createdAt;
  final FediverseAccount account;
  final String content;
  final String? url;
  final String spoilerText;
  final bool sensitive;
  final String visibility;
  final String? inReplyToId;
  final String? inReplyToAccountId;
  final FediverseStatus? reblog;
  final List<MediaAttachment> mediaAttachments;
  final Poll? poll;
  final PreviewCard? card;
  final List<CustomEmoji> emojis;
  final List<FilterResult> filtered;
  final int favouritesCount;
  final int reblogsCount;
  final int repliesCount;
  final bool favourited;
  final bool reblogged;
  final bool bookmarked;
  final String? language;
  final DateTime? editedAt;

  factory FediverseStatus.fromJson(Map<String, dynamic> json) {
    final accountMap = _asMap(json['account']) ?? const <String, dynamic>{};
    final reblogMap = _asMap(json['reblog']);
    final pollMap = _asMap(json['poll']);
    final cardMap = _asMap(json['card']);

    return FediverseStatus(
      id: _asString(json['id']) ?? '',
      uri: _asString(json['uri']) ?? '',
      createdAt: _asDateTime(json['created_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      account: FediverseAccount.fromJson(accountMap),
      content: _asString(json['content']) ?? '',
      url: _asString(json['url']),
      spoilerText: _asString(json['spoiler_text']) ?? '',
      sensitive: _asBool(json['sensitive']) ?? false,
      visibility: _asString(json['visibility']) ?? 'public',
      inReplyToId: _asString(json['in_reply_to_id']),
      inReplyToAccountId: _asString(json['in_reply_to_account_id']),
      reblog: reblogMap != null ? FediverseStatus.fromJson(reblogMap) : null,
      mediaAttachments: _asList(json['media_attachments'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(MediaAttachment.fromJson)
          .toList(growable: false),
      poll: pollMap != null ? Poll.fromJson(pollMap) : null,
      card: cardMap != null ? PreviewCard.fromJson(cardMap) : null,
      emojis: _asList(json['emojis'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(CustomEmoji.fromJson)
          .toList(growable: false),
      filtered: _asList(json['filtered'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(FilterResult.fromJson)
          .toList(growable: false),
      favouritesCount: _asInt(json['favourites_count']) ?? 0,
      reblogsCount: _asInt(json['reblogs_count']) ?? 0,
      repliesCount: _asInt(json['replies_count']) ?? 0,
      favourited: _asBool(json['favourited']) ?? false,
      reblogged: _asBool(json['reblogged']) ?? false,
      bookmarked: _asBool(json['bookmarked']) ?? false,
      language: _asString(json['language']),
      editedAt: _asDateTime(json['edited_at']),
    );
  }
}

class StatusContext {
  const StatusContext({
    required this.ancestors,
    required this.descendants,
  });

  final List<FediverseStatus> ancestors;
  final List<FediverseStatus> descendants;

  factory StatusContext.fromJson(Map<String, dynamic> json) {
    return StatusContext(
      ancestors: _asList(json['ancestors'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(FediverseStatus.fromJson)
          .toList(growable: false),
      descendants: _asList(json['descendants'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(FediverseStatus.fromJson)
          .toList(growable: false),
    );
  }
}

class AccountRelationship {
  const AccountRelationship({
    required this.id,
    this.following = false,
    this.blocking = false,
    this.muting = false,
    this.domainBlocking = false,
  });

  final String id;
  final bool following;
  final bool blocking;
  final bool muting;
  final bool domainBlocking;

  factory AccountRelationship.fromJson(Map<String, dynamic> json) {
    return AccountRelationship(
      id: _asString(json['id']) ?? '',
      following: _asBool(json['following']) ?? false,
      blocking: _asBool(json['blocking']) ?? false,
      muting: _asBool(json['muting']) ?? false,
      domainBlocking: _asBool(json['domain_blocking']) ?? false,
    );
  }
}

class SearchResults {
  const SearchResults({
    this.accounts = const [],
    this.statuses = const [],
    this.hashtags = const [],
  });

  final List<FediverseAccount> accounts;
  final List<FediverseStatus> statuses;
  final List<String> hashtags;

  factory SearchResults.fromJson(Map<String, dynamic> json) {
    return SearchResults(
      accounts: _asList(json['accounts'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(FediverseAccount.fromJson)
          .toList(growable: false),
      statuses: _asList(json['statuses'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map(FediverseStatus.fromJson)
          .toList(growable: false),
      hashtags: _asList(json['hashtags'])
          .map(_asMap)
          .whereType<Map<String, dynamic>>()
          .map((h) => _asString(h['name']) ?? '')
          .where((name) => name.isNotEmpty)
          .toList(growable: false),
    );
  }
}

class FediverseNotification {
  const FediverseNotification({
    required this.id,
    required this.type,
    required this.createdAt,
    required this.account,
    this.status,
  });

  final String id;
  final String type;
  final DateTime createdAt;
  final FediverseAccount account;
  final FediverseStatus? status;

  factory FediverseNotification.fromJson(Map<String, dynamic> json) {
    final accountMap = _asMap(json['account']) ?? const <String, dynamic>{};
    final statusMap = _asMap(json['status']);
    return FediverseNotification(
      id: _asString(json['id']) ?? '',
      type: _asString(json['type']) ?? 'unknown',
      createdAt: _asDateTime(json['created_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      account: FediverseAccount.fromJson(accountMap),
      status: statusMap != null ? FediverseStatus.fromJson(statusMap) : null,
    );
  }
}

class CreateStatusRequest {
  const CreateStatusRequest({
    required this.status,
    required this.idempotencyKey,
    this.inReplyToId,
    this.mediaIds = const [],
    this.sensitive = false,
    this.spoilerText,
    this.visibility = 'public',
    this.language,
    this.scheduledAt,
  });

  final String status;
  final String idempotencyKey;
  final String? inReplyToId;
  final List<String> mediaIds;
  final bool sensitive;
  final String? spoilerText;
  final String visibility;
  final String? language;
  final DateTime? scheduledAt;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'status': status,
      if (inReplyToId != null) 'in_reply_to_id': inReplyToId,
      if (mediaIds.isNotEmpty) 'media_ids': mediaIds,
      'sensitive': sensitive,
      if (spoilerText != null && spoilerText!.isNotEmpty)
        'spoiler_text': spoilerText,
      'visibility': visibility,
      if (language != null && language!.isNotEmpty) 'language': language,
      if (scheduledAt != null)
        'scheduled_at': scheduledAt!.toUtc().toIso8601String(),
    };
  }
}

String? _asString(Object? value) => value is String ? value : value?.toString();

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

bool? _asBool(Object? value) {
  if (value is bool) return value;
  if (value is String) {
    if (value == 'true') return true;
    if (value == 'false') return false;
  }
  return null;
}

DateTime? _asDateTime(Object? value) {
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value);
  }
  return null;
}

Map<String, dynamic>? _asMap(Object? value) =>
    value is Map<String, dynamic> ? value : null;

List<Object?> _asList(Object? value) =>
    value is List<Object?> ? value : const [];
