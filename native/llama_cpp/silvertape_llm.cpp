// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

#include "silvertape_llm.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "llama.h"

struct st_llm_handle {
  llama_model* model = nullptr;
  llama_context* ctx = nullptr;
  int32_t n_ctx = 4096;
  int32_t n_threads = 4;
};

extern "C" {

st_llm_handle* st_llm_load(
    const char* model_path,
    int32_t n_ctx,
    int32_t n_threads,
    int32_t n_gpu_layers) {
  if (!model_path) return nullptr;

  llama_backend_init();

  llama_model_params mparams = llama_model_default_params();
  mparams.use_mmap = true;
  mparams.n_gpu_layers = n_gpu_layers;

  llama_model* model = llama_model_load_from_file(model_path, mparams);
  if (!model && n_gpu_layers != 0) {
    // Safe automatic fallback to CPU if GPU backend initialization fails.
    mparams.n_gpu_layers = 0;
    model = llama_model_load_from_file(model_path, mparams);
  }
  if (!model) return nullptr;

  llama_context_params cparams = llama_context_default_params();
  cparams.n_ctx = static_cast<uint32_t>(n_ctx > 0 ? n_ctx : 4096);
  cparams.n_threads = n_threads > 0 ? n_threads : 4;
  cparams.n_threads_batch = cparams.n_threads;

  llama_context* ctx = llama_init_from_model(model, cparams);
  if (!ctx) {
    llama_model_free(model);
    return nullptr;
  }

  auto* handle = new st_llm_handle();
  handle->model = model;
  handle->ctx = ctx;
  handle->n_ctx = static_cast<int32_t>(cparams.n_ctx);
  handle->n_threads = cparams.n_threads;
  return handle;
}

int32_t st_llm_generate(
    st_llm_handle* handle,
    const char* system_prompt,
    const char* user_prompt,
    int32_t max_tokens,
    float temperature,
    uint32_t seed,
    char* out_buf,
    int32_t out_buf_size) {
  if (!handle || !handle->model || !handle->ctx || !out_buf || out_buf_size <= 1) {
    return -1;
  }

  const llama_vocab* vocab = llama_model_get_vocab(handle->model);
  std::string prompt = std::string("<|im_start|>system\n") +
                       (system_prompt ? system_prompt : "") +
                       "<|im_end|>\n<|im_start|>user\n" +
                       (user_prompt ? user_prompt : "") +
                       " /no_think<|im_end|>\n<|im_start|>assistant\n";

  const int n_prompt = -llama_tokenize(
      vocab, prompt.c_str(), static_cast<int32_t>(prompt.size()), nullptr, 0, true, true);
  if (n_prompt <= 0 || n_prompt >= handle->n_ctx) {
    return -2;
  }

  std::vector<llama_token> tokens(static_cast<size_t>(n_prompt));
  if (llama_tokenize(
          vocab,
          prompt.c_str(),
          static_cast<int32_t>(prompt.size()),
          tokens.data(),
          static_cast<int32_t>(tokens.size()),
          true,
          true) < 0) {
    return -3;
  }

  // Each summary starts from an empty KV cache, so previous prompts cannot leak into
  // the next one. The pinned llama.cpp (b5092) exposes this as llama_kv_self_clear.
  llama_kv_self_clear(handle->ctx);

  llama_batch batch = llama_batch_get_one(tokens.data(), static_cast<int32_t>(tokens.size()));
  if (llama_decode(handle->ctx, batch) != 0) {
    return -4;
  }

  auto sparams = llama_sampler_chain_default_params();
  llama_sampler* smpl = llama_sampler_chain_init(sparams);
  llama_sampler_chain_add(smpl, llama_sampler_init_penalties(64, 1.1f, 0.0f, 0.0f));
  llama_sampler_chain_add(smpl, llama_sampler_init_temp(temperature));
  llama_sampler_chain_add(smpl, llama_sampler_init_dist(seed));

  std::string result;
  llama_token new_token_id = 0;
  const int32_t limit = max_tokens > 0 ? max_tokens : 160;

  for (int32_t i = 0; i < limit; ++i) {
    new_token_id = llama_sampler_sample(smpl, handle->ctx, -1);
    if (llama_vocab_is_eog(vocab, new_token_id)) break;

    char piece[256];
    int n = llama_token_to_piece(vocab, new_token_id, piece, sizeof(piece), 0, true);
    if (n > 0) {
      result.append(piece, static_cast<size_t>(n));
    }

    batch = llama_batch_get_one(&new_token_id, 1);
    if (llama_decode(handle->ctx, batch) != 0) break;
  }

  llama_sampler_free(smpl);

  const size_t copy_len =
      std::min(result.size(), static_cast<size_t>(out_buf_size - 1));
  std::memcpy(out_buf, result.data(), copy_len);
  out_buf[copy_len] = '\0';
  return 0;
}

void st_llm_unload(st_llm_handle* handle) {
  if (!handle) return;
  if (handle->ctx) llama_free(handle->ctx);
  if (handle->model) llama_model_free(handle->model);
  delete handle;
}

}  // extern "C"
