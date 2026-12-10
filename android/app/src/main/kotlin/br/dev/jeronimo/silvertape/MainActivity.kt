// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

package br.dev.jeronimo.silvertape

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(
      flutterEngine.dartExecutor.binaryMessenger,
      "br.dev.jeronimo.silvertape/os_llm"
    ).setMethodCallHandler { call, result ->
      when (call.method) {
        // ML Kit GenAI / Gemini Nano stays disabled until §3.2 & §9 audit (§4, PLAN.md).
        "checkAvailability" -> result.success(mapOf("available" to false))
        "summarize" -> result.error(
          "unavailable",
          "OS local LLM is not enabled on this Android build; using llama.cpp.",
          null
        )
        else -> result.notImplemented()
      }
    }
  }
}
