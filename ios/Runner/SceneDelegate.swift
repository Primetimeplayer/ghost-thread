import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    for context in connectionOptions.urlContexts { forward(context.url) }
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: contexts)
    for context in contexts { forward(context.url) }
  }

  private func forward(_ url: URL) {
    guard url.scheme == "ghostthread", url.host == "capture",
          URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .contains(where: { $0.name == "homeWidget" }) != true else { return }
    GhostAutomationBridge.receive("link", url.absoluteString)
  }
}
