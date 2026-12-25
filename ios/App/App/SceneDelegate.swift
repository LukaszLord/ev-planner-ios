import UIKit
import Capacitor

// EV Planner: okno aplikacji (Capacitor) + obsługa linków z widżetów.
// Widżet otwiera adres evplanner://stacja/123 – zamieniamy go na stronę aplikacji z tą stacją
// (https://ev.firefly-poland.pl/?stacja=123) i ładujemy w oknie aplikacji.
class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = EvBridgeViewController() // okno Capacitora z wtyczką EvCar (dane jazdy dla CarPlay)
        window?.makeKeyAndVisible()

        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)

        // zimny start z widżetu: strona startowa musi się najpierw zacząć ładować, potem podmieniamy adres
        if let url = connectionOptions.urlContexts.first?.url {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.openFromWidget(url) }
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        // aplikacja już działa: link z widżetu otwieramy od razu
        if let url = URLContexts.first?.url, url.scheme == "evplanner" { openFromWidget(url); return }
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }

    /// evplanner://stacja/123 → https://ev.firefly-poland.pl/?stacja=123 ; evplanner://mapa → strona główna.
    private func openFromWidget(_ url: URL) {
        guard url.scheme == "evplanner",
              let web = (window?.rootViewController as? CAPBridgeViewController)?.webView else { return }
        var target = "https://ev.firefly-poland.pl/"
        if url.host == "stacja", let id = Int(url.lastPathComponent) { target += "?stacja=\(id)" }
        if let u = URL(string: target) { web.load(URLRequest(url: u)) }
    }
}
