// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import Flutter
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum OsLlmChannel {
  static let channelName = "br.dev.jeronimo.silvertape/os_llm"

  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "OsLlmChannel") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "checkAvailability":
        handleAvailability(call: call, result: result)
      case "summarize":
        handleSummarize(call: call, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func handleAvailability(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let model = SystemLanguageModel.default
      let available = model.availability == .available
      result([
        "available": available,
        "providerName": "Apple Foundation Models",
        "contextTokenBudget": 3396,
      ])
      return
    }
    #endif
    result(["available": false])
  }

  private static func handleSummarize(
    call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      guard
        let args = call.arguments as? [String: Any],
        let systemPrompt = args["systemPrompt"] as? String,
        let userPrompt = args["userPrompt"] as? String
      else {
        result(FlutterError(code: "invalid_args", message: "Missing prompt", details: nil))
        return
      }

      Task {
        do {
          let session = LanguageModelSession(instructions: systemPrompt)
          let response = try await session.respond(to: userPrompt)
          await MainActor.run {
            result(response.content)
          }
        } catch {
          await MainActor.run {
            result(
              FlutterError(
                code: "generation_error",
                message: error.localizedDescription,
                details: nil
              )
            )
          }
        }
      }
      return
    }
    #endif
    result(
      FlutterError(
        code: "unavailable",
        message: "Apple Foundation Models requires iOS 26+ and Apple Intelligence.",
        details: nil
      )
    )
  }
}
