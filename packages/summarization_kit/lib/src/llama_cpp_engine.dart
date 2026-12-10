// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'output_validator.dart';
import 'summarization_engine.dart';

class LlamaCppConfig {
  const LlamaCppConfig({
    required this.modelPath,
    this.nCtx = 4096,
    this.nThreads = 4,
    this.nGpuLayers = -1,
    this.maxTokens = 160,
    this.temperature = 0.3,
    this.seed = 42,
    this.libraryPath,
  });

  final String modelPath;
  final int nCtx;
  final int nThreads;
  /// `-1` offloads all supported layers to Metal/Vulkan; `0` forces CPU.
  final int nGpuLayers;
  final int maxTokens;
  final double temperature;
  final int seed;
  final String? libraryPath;
}

/// Abstract native runtime wrapper so [LlamaCppSummarizationEngine] can run
/// via `dart:ffi` in production and via an in-memory stub in CI tests.
abstract interface class LlamaNativeRuntime {
  Future<void> load(LlamaCppConfig config);
  Future<String> generate({
    required String systemPrompt,
    required String userPrompt,
    required int maxTokens,
    required double temperature,
    required int seed,
  });
  Future<void> unload();
}

/// FFI-backed [LlamaNativeRuntime] executing inference inside a dedicated [Isolate] (§6.3).
class IsolateLlamaRuntime implements LlamaNativeRuntime {
  SendPort? _workerPort;
  Isolate? _isolate;

  @override
  Future<void> load(LlamaCppConfig config) async {
    if (_isolate != null) return;
    final ready = ReceivePort();
    _isolate = await Isolate.spawn(_workerMain, ready.sendPort);
    _workerPort = await ready.first as SendPort;
    ready.close();

    final reply = ReceivePort();
    _workerPort!.send(_WorkerLoadCmd(config, reply.sendPort));
    final result = await reply.first;
    reply.close();
    if (result is String && result.startsWith('ERR:')) {
      await unload();
      throw StateError(result);
    }
  }

  @override
  Future<String> generate({
    required String systemPrompt,
    required String userPrompt,
    required int maxTokens,
    required double temperature,
    required int seed,
  }) async {
    final port = _workerPort;
    if (port == null) {
      throw StateError('LlamaCpp runtime is not loaded.');
    }
    final reply = ReceivePort();
    port.send(
      _WorkerGenCmd(
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        maxTokens: maxTokens,
        temperature: temperature,
        seed: seed,
        replyTo: reply.sendPort,
      ),
    );
    final result = await reply.first;
    reply.close();
    if (result is String && result.startsWith('ERR:')) {
      throw StateError(result);
    }
    return result as String;
  }

  @override
  Future<void> unload() async {
    final port = _workerPort;
    if (port != null) {
      final reply = ReceivePort();
      port.send(_WorkerUnloadCmd(reply.sendPort));
      await reply.first;
      reply.close();
    }
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _workerPort = null;
  }

  static void _workerMain(SendPort mainSendPort) {
    final inbox = ReceivePort();
    mainSendPort.send(inbox.sendPort);

    DynamicLibrary? lib;
    Pointer<Void>? handle;

    _StLlmLoadDart? loadFn;
    _StLlmGenerateDart? genFn;
    _StLlmUnloadDart? unloadFn;

    inbox.listen((message) {
      if (message is _WorkerLoadCmd) {
        try {
          lib ??= _openLibrary(message.config.libraryPath);
          loadFn ??= lib!
              .lookupFunction<_StLlmLoadC, _StLlmLoadDart>('st_llm_load');
          genFn ??= lib!
              .lookupFunction<_StLlmGenerateC, _StLlmGenerateDart>(
                  'st_llm_generate');
          unloadFn ??= lib!
              .lookupFunction<_StLlmUnloadC, _StLlmUnloadDart>('st_llm_unload');

          final pathPtr = message.config.modelPath.toNativeUtf8();
          try {
            handle = loadFn!(
              pathPtr,
              message.config.nCtx,
              message.config.nThreads,
              message.config.nGpuLayers,
            );
          } finally {
            calloc.free(pathPtr);
          }
          if (handle == null || handle == nullptr) {
            message.replyTo.send('ERR:Failed to load GGUF model');
          } else {
            message.replyTo.send('OK');
          }
        } catch (e) {
          message.replyTo.send('ERR:$e');
        }
      } else if (message is _WorkerGenCmd) {
        if (handle == null || handle == nullptr || genFn == null) {
          message.replyTo.send('ERR:Model not loaded');
          return;
        }
        const outCap = 16384;
        final sysPtr = message.systemPrompt.toNativeUtf8();
        final usrPtr = message.userPrompt.toNativeUtf8();
        final outRaw = calloc<Uint8>(outCap);
        final outPtr = outRaw.cast<Utf8>();
        try {
          final rc = genFn!(
            handle!,
            sysPtr,
            usrPtr,
            message.maxTokens,
            message.temperature,
            message.seed,
            outPtr,
            outCap,
          );
          if (rc != 0) {
            message.replyTo.send('ERR:llama.cpp generation failed ($rc)');
          } else {
            message.replyTo.send(outPtr.toDartString());
          }
        } finally {
          calloc.free(sysPtr);
          calloc.free(usrPtr);
          calloc.free(outRaw);
        }
      } else if (message is _WorkerUnloadCmd) {
        if (handle != null && handle != nullptr && unloadFn != null) {
          unloadFn!(handle!);
          handle = null;
        }
        message.replyTo.send('OK');
        inbox.close();
      }
    });
  }

  static DynamicLibrary _openLibrary(String? customPath) {
    if (customPath != null && customPath.isNotEmpty) {
      return DynamicLibrary.open(customPath);
    }
    if (Platform.isIOS || Platform.isMacOS) {
      return DynamicLibrary.process();
    }
    if (Platform.isWindows) {
      return DynamicLibrary.open('silvertape_llm.dll');
    }
    return DynamicLibrary.open('libsilvertape_llm.so');
  }
}

/// Self-hosted `llama.cpp` + Qwen 4-bit GGUF summarization engine (§6.3).
class LlamaCppSummarizationEngine implements SummarizationEngine {
  LlamaCppSummarizationEngine({
    required this.config,
    LlamaNativeRuntime? runtime,
  }) : _runtime = runtime ?? IsolateLlamaRuntime();

  final LlamaCppConfig config;
  final LlamaNativeRuntime _runtime;
  bool _loaded = false;

  @override
  EngineId get id => EngineId.llamaCpp;

  @override
  String get displayName => 'Qwen3-1.7B · llama.cpp';

  @override
  int get contextTokenBudget => (config.nCtx - 700).clamp(512, config.nCtx);

  @override
  Future<void> prepare() async {
    if (_loaded) return;
    await _runtime.load(config);
    _loaded = true;
  }

  @override
  Future<ClusterSummaryResult> summarize(ClusterRequest request) async {
    if (!_loaded) {
      await prepare();
    }
    final raw = await _runtime.generate(
      systemPrompt: request.systemPrompt,
      userPrompt: request.userPrompt,
      maxTokens: config.maxTokens,
      temperature: config.temperature,
      seed: config.seed,
    );
    final cleaned = OutputValidator().validate(raw, request.userPrompt) ?? '';
    return ClusterSummaryResult(text: cleaned);
  }

  @override
  Future<void> unload() async {
    if (!_loaded) return;
    await _runtime.unload();
    _loaded = false;
  }
}

typedef _StLlmLoadC = Pointer<Void> Function(
  Pointer<Utf8> modelPath,
  Int32 nCtx,
  Int32 nThreads,
  Int32 nGpuLayers,
);
typedef _StLlmLoadDart = Pointer<Void> Function(
  Pointer<Utf8> modelPath,
  int nCtx,
  int nThreads,
  int nGpuLayers,
);

typedef _StLlmGenerateC = Int32 Function(
  Pointer<Void> handle,
  Pointer<Utf8> systemPrompt,
  Pointer<Utf8> userPrompt,
  Int32 maxTokens,
  Float temperature,
  Uint32 seed,
  Pointer<Utf8> outBuf,
  Int32 outBufSize,
);
typedef _StLlmGenerateDart = int Function(
  Pointer<Void> handle,
  Pointer<Utf8> systemPrompt,
  Pointer<Utf8> userPrompt,
  int maxTokens,
  double temperature,
  int seed,
  Pointer<Utf8> outBuf,
  int outBufSize,
);

typedef _StLlmUnloadC = Void Function(Pointer<Void> handle);
typedef _StLlmUnloadDart = void Function(Pointer<Void> handle);

class _WorkerLoadCmd {
  const _WorkerLoadCmd(this.config, this.replyTo);
  final LlamaCppConfig config;
  final SendPort replyTo;
}

class _WorkerGenCmd {
  const _WorkerGenCmd({
    required this.systemPrompt,
    required this.userPrompt,
    required this.maxTokens,
    required this.temperature,
    required this.seed,
    required this.replyTo,
  });

  final String systemPrompt;
  final String userPrompt;
  final int maxTokens;
  final double temperature;
  final int seed;
  final SendPort replyTo;
}

class _WorkerUnloadCmd {
  const _WorkerUnloadCmd(this.replyTo);
  final SendPort replyTo;
}
