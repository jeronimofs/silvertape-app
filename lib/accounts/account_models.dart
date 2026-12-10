// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:convert';
import 'dart:io';

import 'package:fediverse_kit/fediverse_kit.dart';
import 'package:flutter/foundation.dart';

/// Persisted account record keyed by `(serverHost, accountId)` (§11).
@immutable
class StoredAccount {
  const StoredAccount({
    required this.serverHost,
    required this.accountId,
    required this.handle,
    required this.displayName,
    this.avatarUrl,
    this.maxCharacters = 500,
    this.needsRelogin = false,
  });

  final String serverHost;
  final String accountId;
  final String handle;
  final String displayName;
  final String? avatarUrl;
  final int maxCharacters;
  final bool needsRelogin;

  String get accountKey => '$serverHost::$accountId';

  AccountContext toContext(String accessToken) {
    return AccountContext(
      serverBaseUrl: Uri(scheme: 'https', host: serverHost),
      accountId: accountId,
      accessToken: accessToken,
    );
  }

  StoredAccount copyWith({
    String? displayName,
    String? avatarUrl,
    int? maxCharacters,
    bool? needsRelogin,
  }) {
    return StoredAccount(
      serverHost: serverHost,
      accountId: accountId,
      handle: handle,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      maxCharacters: maxCharacters ?? this.maxCharacters,
      needsRelogin: needsRelogin ?? this.needsRelogin,
    );
  }

  Map<String, dynamic> toJson() => {
        'serverHost': serverHost,
        'accountId': accountId,
        'handle': handle,
        'displayName': displayName,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        'maxCharacters': maxCharacters,
        'needsRelogin': needsRelogin,
      };

  factory StoredAccount.fromJson(Map<String, dynamic> json) {
    return StoredAccount(
      serverHost: json['serverHost'] as String? ?? '',
      accountId: json['accountId'] as String? ?? '',
      handle: json['handle'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String?,
      maxCharacters: json['maxCharacters'] as int? ?? 500,
      needsRelogin: json['needsRelogin'] as bool? ?? false,
    );
  }
}

/// Abstract device-only credential vault (§9, §11).
abstract interface class TokenVault {
  Future<void> writeToken(String accountKey, String token);
  Future<String?> readToken(String accountKey);
  Future<void> deleteToken(String accountKey);
}

/// In-memory [TokenVault] used in tests and initial local development.
class InMemoryTokenVault implements TokenVault {
  final Map<String, String> _tokens = {};

  @override
  Future<void> writeToken(String accountKey, String token) async {
    _tokens[accountKey] = token;
  }

  @override
  Future<String?> readToken(String accountKey) async => _tokens[accountKey];

  @override
  Future<void> deleteToken(String accountKey) async {
    _tokens.remove(accountKey);
  }
}

/// Manages signed-in fediverse accounts and active account selection (§11).
class AccountStore extends ChangeNotifier {
  AccountStore({
    required this.tokenVault,
    this.accountsFile,
  });

  final TokenVault tokenVault;
  final File? accountsFile;
  final List<StoredAccount> _accounts = [];
  String? _activeKey;

  Future<void> loadSaved() async {
    final file = accountsFile;
    if (file == null || !await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, dynamic>) {
        final rawList = decoded['accounts'] as List<Object?>? ?? const [];
        _accounts
          ..clear()
          ..addAll(
            rawList
                .whereType<Map<String, dynamic>>()
                .map(StoredAccount.fromJson),
          );
        _activeKey = decoded['activeKey'] as String?;
        notifyListeners();
      }
    } catch (_) {
      // Ignore corrupt local file safely.
    }
  }

  Future<void> _persist() async {
    final file = accountsFile;
    if (file == null) return;
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        'activeKey': _activeKey,
        'accounts': _accounts.map((a) => a.toJson()).toList(growable: false),
      }),
    );
  }

  List<StoredAccount> get accounts => List.unmodifiable(_accounts);

  StoredAccount? get activeAccount {
    if (_accounts.isEmpty) return null;
    for (final acc in _accounts) {
      if (acc.accountKey == _activeKey) return acc;
    }
    return _accounts.first;
  }

  Future<void> addAccount(StoredAccount account, String accessToken) async {
    await tokenVault.writeToken(account.accountKey, accessToken);
    final existingIdx =
        _accounts.indexWhere((a) => a.accountKey == account.accountKey);
    if (existingIdx >= 0) {
      _accounts[existingIdx] = account.copyWith(needsRelogin: false);
    } else {
      _accounts.add(account);
    }
    _activeKey = account.accountKey;
    await _persist();
    notifyListeners();
  }

  void selectAccount(String accountKey) {
    if (_accounts.any((a) => a.accountKey == accountKey)) {
      _activeKey = accountKey;
      _persist();
      notifyListeners();
    }
  }

  void markNeedsRelogin(String accountKey) {
    final idx = _accounts.indexWhere((a) => a.accountKey == accountKey);
    if (idx < 0) return;
    _accounts[idx] = _accounts[idx].copyWith(needsRelogin: true);
    _persist();
    notifyListeners();
  }

  Future<void> removeAccount(String accountKey) async {
    await tokenVault.deleteToken(accountKey);
    _accounts.removeWhere((a) => a.accountKey == accountKey);
    if (_activeKey == accountKey) {
      _activeKey = _accounts.isNotEmpty ? _accounts.first.accountKey : null;
    }
    await _persist();
    notifyListeners();
  }

  Future<AccountContext?> activeContext() async {
    final active = activeAccount;
    if (active == null || active.needsRelogin) return null;
    final token = await tokenVault.readToken(active.accountKey);
    if (token == null || token.isEmpty) return null;
    return active.toContext(token);
  }
}
