// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import AuthenticationServices
import Flutter
import UIKit

final class OAuthChannel: NSObject, ASWebAuthenticationPresentationContextProviding {
  static let channelName = "br.dev.jeronimo.silvertape/oauth"
  private static let shared = OAuthChannel()
  private var activeSession: ASWebAuthenticationSession?

  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "OAuthChannel") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      if call.method == "authenticate" {
        shared.authenticate(call: call, result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func authenticate(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let urlString = args["url"] as? String,
      let url = URL(string: urlString),
      let callbackScheme = args["callbackScheme"] as? String
    else {
      result(FlutterError(code: "invalid_args", message: "Missing OAuth url or scheme", details: nil))
      return
    }

    DispatchQueue.main.async {
      let session = ASWebAuthenticationSession(
        url: url,
        callbackURLScheme: callbackScheme
      ) { [weak self] callbackURL, error in
        self?.activeSession = nil
        if let error = error as? ASWebAuthenticationSessionError,
           error.code == .canceledLogin {
          result(FlutterError(code: "cancelled", message: "Login cancelado pelo usuário.", details: nil))
          return
        }
        if let error = error {
          result(FlutterError(code: "auth_failed", message: error.localizedDescription, details: nil))
          return
        }
        guard let callbackURL = callbackURL else {
          result(FlutterError(code: "no_callback", message: "Nenhuma URL de retorno recebida.", details: nil))
          return
        }
        result(callbackURL.absoluteString)
      }
      session.presentationContextProvider = self
      session.prefersEphemeralWebBrowserSession = false
      self.activeSession = session
      if !session.start() {
        self.activeSession = nil
        result(FlutterError(code: "start_failed", message: "Não foi possível abrir o navegador de login.", details: nil))
      }
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    for scene in scenes {
      if let window = scene.windows.first(where: { $0.isKeyWindow }) {
        return window
      }
      if let window = scene.windows.first {
        return window
      }
    }
    return ASPresentationAnchor()
  }
}
