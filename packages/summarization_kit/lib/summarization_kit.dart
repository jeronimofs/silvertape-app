// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

/// On-device summarization engine interfaces, pipeline, and runtime selectors.
/// MUST NOT depend on any networking libraries (§6.1).
library;

export 'src/digest_pipeline.dart';
export 'src/engine_selector.dart';
export 'src/llama_cpp_engine.dart';
export 'src/map_reduce_summarizer.dart';
export 'src/os_local_engine.dart';
export 'src/output_validator.dart';
export 'src/prompt_builder.dart';
export 'src/summarization_engine.dart';
