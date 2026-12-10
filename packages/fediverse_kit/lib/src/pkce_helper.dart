// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// PKCE (RFC 7636) `S256` and OAuth `state` generator.
class PkcePair {
  const PkcePair({
    required this.codeVerifier,
    required this.codeChallenge,
    required this.state,
  });

  final String codeVerifier;
  final String codeChallenge;
  final String state;
}

class PkceHelper {
  const PkceHelper._();

  /// Generates a fresh PKCE `code_verifier`, `S256` `code_challenge`, and `state`.
  static PkcePair generate([Random? random]) {
    final rng = random ?? Random.secure();
    final verifierBytes = Uint8List(32);
    for (var i = 0; i < verifierBytes.length; i++) {
      verifierBytes[i] = rng.nextInt(256);
    }
    final verifier = _base64UrlNoPad(verifierBytes);

    final stateBytes = Uint8List(24);
    for (var i = 0; i < stateBytes.length; i++) {
      stateBytes[i] = rng.nextInt(256);
    }
    final state = _base64UrlNoPad(stateBytes);

    return PkcePair(
      codeVerifier: verifier,
      codeChallenge: codeChallengeS256(verifier),
      state: state,
    );
  }

  /// Computes `BASE64URL-ENCODE(SHA256(ASCII(code_verifier)))` without padding.
  static String codeChallengeS256(String codeVerifier) {
    final digest = sha256.convert(ascii.encode(codeVerifier));
    return _base64UrlNoPad(digest.bytes);
  }

  static String _base64UrlNoPad(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}
