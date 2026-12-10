// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:async';
import 'dart:collection';
import 'dart:io';

/// Coordinates bounded concurrency and Mastodon `X-RateLimit-*` / HTTP 429 backoff.
class RateLimiter {
  RateLimiter({
    this.maxConcurrent = 4,
    this.defaultRetryDelay = const Duration(seconds: 2),
    DateTime Function()? clock,
    Future<void> Function(Duration)? sleeper,
  })  : _clock = clock ?? DateTime.now,
        _sleeper = sleeper ?? Future<void>.delayed;

  final int maxConcurrent;
  final Duration defaultRetryDelay;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _sleeper;

  final Map<String, _BucketState> _buckets = {};

  /// Runs [action] under the concurrency semaphore for [bucketKey] and retries
  /// on HTTP 429 responses using `Retry-After` / `X-RateLimit-Reset`.
  Future<T> schedule<T>(
    String bucketKey,
    Future<T> Function() action, {
    int maxRetries = 3,
  }) async {
    final bucket = _buckets.putIfAbsent(
      bucketKey,
      () => _BucketState(maxConcurrent),
    );

    await bucket.acquire();
    try {
      var attempt = 0;
      while (true) {
        final blockedUntil = bucket.blockedUntil;
        if (blockedUntil != null) {
          final wait = blockedUntil.difference(_clock());
          if (wait > Duration.zero) {
            await _sleeper(wait);
          }
          bucket.blockedUntil = null;
        }

        try {
          return await action();
        } on RateLimitHitException catch (e) {
          attempt++;
          if (attempt > maxRetries) rethrow;
          final delay = e.retryAfter ?? defaultRetryDelay;
          bucket.blockedUntil = _clock().add(delay);
          await _sleeper(delay);
          bucket.blockedUntil = null;
        }
      }
    } finally {
      bucket.release();
    }
  }

  /// Updates quota state from Mastodon response headers.
  void recordHeaders(String bucketKey, Map<String, String> headers) {
    final normalized = <String, String>{
      for (final entry in headers.entries) entry.key.toLowerCase(): entry.value,
    };

    final remaining = int.tryParse(normalized['x-ratelimit-remaining'] ?? '');
    if (remaining != null && remaining <= 1) {
      final resetAt = _parseReset(normalized['x-ratelimit-reset']);
      if (resetAt != null && resetAt.isAfter(_clock())) {
        final bucket = _buckets.putIfAbsent(
          bucketKey,
          () => _BucketState(maxConcurrent),
        );
        bucket.blockedUntil = resetAt;
      }
    }
  }

  /// Parses `Retry-After` (delta-seconds or HTTP-date) or `X-RateLimit-Reset`.
  Duration? parseRetryDelay(Map<String, String> headers) {
    final normalized = <String, String>{
      for (final entry in headers.entries) entry.key.toLowerCase(): entry.value,
    };

    final retryAfter = normalized['retry-after']?.trim();
    if (retryAfter != null && retryAfter.isNotEmpty) {
      final seconds = int.tryParse(retryAfter);
      if (seconds != null && seconds >= 0) {
        return Duration(seconds: seconds);
      }
      try {
        final date = HttpDate.parse(retryAfter);
        final diff = date.difference(_clock());
        return diff > Duration.zero ? diff : Duration.zero;
      } on HttpException {
        // Ignore malformed HTTP-date and fall through.
      }
    }

    final resetAt = _parseReset(normalized['x-ratelimit-reset']);
    if (resetAt != null) {
      final diff = resetAt.difference(_clock());
      return diff > Duration.zero ? diff : Duration.zero;
    }

    return null;
  }

  DateTime? _parseReset(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim());
  }
}

/// Internal exception thrown when an HTTP 429 is received inside [RateLimiter.schedule].
class RateLimitHitException implements Exception {
  const RateLimitHitException({this.retryAfter});
  final Duration? retryAfter;
}

class _BucketState {
  _BucketState(this.maxConcurrent);

  final int maxConcurrent;
  int _active = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  DateTime? blockedUntil;

  Future<void> acquire() {
    if (_active < maxConcurrent) {
      _active++;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _waiters.addLast(completer);
    return completer.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      final next = _waiters.removeFirst();
      next.complete();
    } else if (_active > 0) {
      _active--;
    }
  }
}
