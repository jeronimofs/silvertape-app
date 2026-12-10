// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter/services.dart';

import 'account_models.dart';

/// Launches the OS system browser auth session (RFC 8252).
abstract interface class OAuthSessionLauncher {
  Future<Uri> authenticate({
    required Uri authUrl,
    required String callbackScheme,
  });
}

class PlatformOAuthLauncher implements OAuthSessionLauncher {
  static const MethodChannel _channel = MethodChannel(
    'br.dev.jeronimo.silvertape/oauth',
  );

  @override
  Future<Uri> authenticate({
    required Uri authUrl,
    required String callbackScheme,
  }) async {
    try {
      final callback = await _channel.invokeMethod<String>(
        'authenticate',
        <String, Object?>{
          'url': authUrl.toString(),
          'callbackScheme': callbackScheme,
        },
      );
      if (callback == null || callback.isEmpty) {
        throw StateError('Nenhuma URL de retorno OAuth recebida.');
      }
      return Uri.parse(callback);
    } on MissingPluginException {
      throw UnsupportedError(
        'OAuth nativo no navegador do sistema ainda não implementado nesta plataforma.',
      );
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'Falha na autenticação OAuth (${e.code}).');
    }
  }
}

/// Device-only OS Keychain [TokenVault] backed by native `VaultChannel` (§9).
class PlatformTokenVault implements TokenVault {
  static const MethodChannel _channel = MethodChannel(
    'br.dev.jeronimo.silvertape/vault',
  );
  final InMemoryTokenVault _fallback = InMemoryTokenVault();

  @override
  Future<void> writeToken(String accountKey, String token) async {
    try {
      await _channel.invokeMethod<void>(
        'write',
        <String, Object?>{'key': accountKey, 'value': token},
      );
    } on MissingPluginException {
      await _fallback.writeToken(accountKey, token);
    }
  }

  @override
  Future<String?> readToken(String accountKey) async {
    try {
      return await _channel.invokeMethod<String>(
        'read',
        <String, Object?>{'key': accountKey},
      );
    } on MissingPluginException {
      return _fallback.readToken(accountKey);
    }
  }

  @override
  Future<void> deleteToken(String accountKey) async {
    try {
      await _channel.invokeMethod<void>(
        'delete',
        <String, Object?>{'key': accountKey},
      );
    } on MissingPluginException {
      await _fallback.deleteToken(accountKey);
    }
  }
}

class OAuthLoginResult {
  const OAuthLoginResult({
    required this.account,
    required this.accessToken,
  });

  final StoredAccount account;
  final String accessToken;
}

/// Orchestrates real OAuth 2.0 + PKCE (`S256`) login against Mastodon-compatible servers (§2.1).
class OAuthCoordinator {
  OAuthCoordinator({
    required this.backend,
    OAuthSessionLauncher? launcher,
    this.callbackScheme = 'silvertape',
  }) : _launcher = launcher ?? PlatformOAuthLauncher();

  final FediverseBackend backend;
  final OAuthSessionLauncher _launcher;
  final String callbackScheme;

  String get redirectUri => '$callbackScheme://oauth';

  Future<OAuthLoginResult> login(String rawServerInput) async {
    final baseUrl = InstanceNormalizer.normalizeBaseUrl(rawServerInput);
    final metadata = await backend.discoverOAuthMetadata(baseUrl);
    final app = await backend.registerApp(
      baseUrl: baseUrl,
      clientName: 'SilverTape',
      redirectUri: redirectUri,
      scopes: 'read write follow',
      website: 'https://github.com/jeronimofs/silvertape-app',
    );

    final pkce = PkceHelper.generate();
    final authUrl = backend.buildAuthorizationUrl(
      metadata: metadata,
      clientId: app.clientId,
      redirectUri: redirectUri,
      pkce: pkce,
      scopes: 'read write follow',
    );

    final callbackUri = await _launcher.authenticate(
      authUrl: authUrl,
      callbackScheme: callbackScheme,
    );

    final error = callbackUri.queryParameters['error'];
    if (error != null && error.isNotEmpty) {
      final desc = callbackUri.queryParameters['error_description'];
      throw StateError(desc ?? 'Erro OAuth: $error');
    }

    final returnedState = callbackUri.queryParameters['state'];
    if (returnedState != pkce.state) {
      throw StateError('Falha de segurança OAuth: parâmetro state inválido.');
    }

    final code = callbackUri.queryParameters['code'];
    if (code == null || code.isEmpty) {
      throw StateError('Código de autorização OAuth ausente na resposta.');
    }

    final token = await backend.exchangeCodeForToken(
      metadata: metadata,
      clientId: app.clientId,
      clientSecret: app.clientSecret,
      redirectUri: redirectUri,
      code: code,
      codeVerifier: pkce.codeVerifier,
    );

    final tempCtx = AccountContext(
      serverBaseUrl: baseUrl,
      accountId: '',
      accessToken: token.accessToken,
    );
    final profile = await backend.verifyCredentials(tempCtx);
    final instanceInfo = await backend.fetchInstanceInfo(baseUrl);

    final handle = profile.acct.contains('@')
        ? profile.acct
        : '${profile.username}@${baseUrl.host}';

    final stored = StoredAccount(
      serverHost: baseUrl.host,
      accountId: profile.id,
      handle: handle,
      displayName:
          profile.displayName.isNotEmpty ? profile.displayName : profile.username,
      avatarUrl: profile.avatar,
      maxCharacters: instanceInfo.maxCharacters,
    );

    return OAuthLoginResult(
      account: stored,
      accessToken: token.accessToken,
    );
  }
}
