// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ModelCatalogEntry {
  const ModelCatalogEntry({
    required this.id,
    required this.displayName,
    required this.filename,
    required this.downloadUrl,
    required this.expectedBytes,
    required this.expectedSha256,
    required this.license,
  });

  final String id;
  final String displayName;
  final String filename;
  final Uri downloadUrl;
  final int expectedBytes;
  final String expectedSha256;
  final String license;

  /// Default Qwen3-1.7B 4-bit GGUF entry (§3.3).
  static final ModelCatalogEntry qwen3_1_7b = ModelCatalogEntry(
    id: 'unsloth/Qwen3-1.7B-GGUF',
    displayName: 'Qwen3-1.7B (Q4_K_M GGUF)',
    filename: 'Qwen3-1.7B-Q4_K_M.gguf',
    downloadUrl: Uri.parse(
      'https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/d7f544eead698dbd1f15126ef60b45a1e1933222/Qwen3-1.7B-Q4_K_M.gguf',
    ),
    expectedBytes: 1107409472,
    expectedSha256:
        'b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897',
    license: 'Apache-2.0',
  );
}

enum ModelDownloadStatus {
  notDownloaded,
  downloading,
  verifying,
  ready,
  failed,
}

/// Manages one-time user-approved GGUF download, HTTP Range resume, and SHA-256 verification (§6.4).
class ModelStore extends ChangeNotifier {
  ModelStore({
    required this.storageDirectory,
    ModelCatalogEntry? catalogEntry,
    http.Client? httpClient,
  })  : entry = catalogEntry ?? ModelCatalogEntry.qwen3_1_7b,
        _client = httpClient ?? http.Client();

  final Directory storageDirectory;
  final ModelCatalogEntry entry;
  final http.Client _client;

  ModelDownloadStatus _status = ModelDownloadStatus.notDownloaded;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  bool _cancelled = false;

  ModelDownloadStatus get status => _status;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes > 0 ? _totalBytes : entry.expectedBytes;
  String? get errorMessage => _errorMessage;

  double get progressFraction {
    final total = totalBytes;
    if (total <= 0) return 0;
    return (_downloadedBytes / total).clamp(0.0, 1.0);
  }

  File get modelFile => File('${storageDirectory.path}/${entry.filename}');
  File get _partialFile => File('${storageDirectory.path}/${entry.filename}.part');

  Future<void> refreshStatus() async {
    if (await modelFile.exists()) {
      _status = ModelDownloadStatus.ready;
      _downloadedBytes = await modelFile.length();
      _totalBytes = _downloadedBytes;
    } else {
      _status = ModelDownloadStatus.notDownloaded;
      _downloadedBytes =
          await _partialFile.exists() ? await _partialFile.length() : 0;
    }
    notifyListeners();
  }

  /// Downloads the GGUF model with HTTP `Range` resume support and verifies SHA-256.
  Future<void> downloadModel({bool verifySha256 = true}) async {
    if (_status == ModelDownloadStatus.downloading) return;
    _cancelled = false;
    _errorMessage = null;
    _status = ModelDownloadStatus.downloading;
    notifyListeners();

    try {
      await storageDirectory.create(recursive: true);
      final partial = _partialFile;
      final existingBytes = await partial.exists() ? await partial.length() : 0;
      _downloadedBytes = existingBytes;

      final request = http.Request('GET', entry.downloadUrl);
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }

      final response = await _client.send(request);
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw HttpException(
          'Falha no download (HTTP ${response.statusCode})',
          uri: entry.downloadUrl,
        );
      }

      final append = response.statusCode == 206 && existingBytes > 0;
      if (!append && existingBytes > 0) {
        _downloadedBytes = 0;
      }
      final contentLen = response.contentLength ?? 0;
      _totalBytes = append ? existingBytes + contentLen : contentLen;
      notifyListeners();

      final sink = partial.openWrite(
        mode: append ? FileMode.append : FileMode.write,
      );
      try {
        await for (final chunk in response.stream) {
          if (_cancelled) {
            await sink.flush();
            await sink.close();
            _status = ModelDownloadStatus.notDownloaded;
            notifyListeners();
            return;
          }
          sink.add(chunk);
          _downloadedBytes += chunk.length;
          notifyListeners();
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      _status = ModelDownloadStatus.verifying;
      notifyListeners();

      if (verifySha256 &&
          entry.expectedSha256 != 'PENDING_PINNED_SHA256') {
        final actualHash = await computeSha256(partial);
        if (actualHash.toLowerCase() != entry.expectedSha256.toLowerCase()) {
          await partial.delete();
          throw StateError(
            'Falha na verificação SHA-256 do modelo (esperado ${entry.expectedSha256}, obtido $actualHash).',
          );
        }
      }

      if (await modelFile.exists()) {
        await modelFile.delete();
      }
      await partial.rename(modelFile.path);
      _status = ModelDownloadStatus.ready;
    } catch (e) {
      _status = ModelDownloadStatus.failed;
      _errorMessage = e.toString();
    } finally {
      notifyListeners();
    }
  }

  void cancelDownload() {
    _cancelled = true;
  }

  Future<void> deleteModel() async {
    if (await modelFile.exists()) {
      await modelFile.delete();
    }
    if (await _partialFile.exists()) {
      await _partialFile.delete();
    }
    _downloadedBytes = 0;
    _status = ModelDownloadStatus.notDownloaded;
    _errorMessage = null;
    notifyListeners();
  }

  static Future<String> computeSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }
}
