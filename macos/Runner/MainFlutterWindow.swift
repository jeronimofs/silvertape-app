import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    OsLlmChannel.register(with: flutterViewController)
    OAuthChannel.register(with: flutterViewController)
    VaultChannel.register(with: flutterViewController)

    super.awakeFromNib()
  }
}
