import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    receive(connectionOptions.urlContexts)
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    receive(contexts)
    let other = contexts.filter { $0.url.scheme?.lowercased() != "vpstellyou" }
    if !other.isEmpty { super.scene(scene, openURLContexts: other) }
  }

  private func receive(_ contexts: Set<UIOpenURLContext>) {
    guard contexts.count == 1, let url = contexts.first?.url,
      let route = RenewalRoute(rawValue: url.absoluteString)
    else { return }
    (UIApplication.shared.delegate as? AppDelegate)?.renewals.open(route)
  }
}
