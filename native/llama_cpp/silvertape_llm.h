// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

#ifndef SILVERTAPE_LLM_H
#define SILVERTAPE_LLM_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct st_llm_handle st_llm_handle;

/// Loads a GGUF model using mmap with `n_ctx` context window and `n_gpu_layers` offload.
/// Returns NULL on failure.
st_llm_handle* st_llm_load(
    const char* model_path,
    int32_t n_ctx,
    int32_t n_threads,
    int32_t n_gpu_layers);

/// Generates a plain-text summary into `out_buf` (null-terminated).
/// Returns 0 on success, non-zero error code on failure.
int32_t st_llm_generate(
    st_llm_handle* handle,
    const char* system_prompt,
    const char* user_prompt,
    int32_t max_tokens,
    float temperature,
    uint32_t seed,
    char* out_buf,
    int32_t out_buf_size);

/// Frees all native model and context memory.
void st_llm_unload(st_llm_handle* handle);

#ifdef __cplusplus
}
#endif

#endif  // SILVERTAPE_LLM_H
