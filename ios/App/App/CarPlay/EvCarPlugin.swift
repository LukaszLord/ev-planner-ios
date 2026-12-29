// EV Planner – CarPlay: most strona → ekran auta. W aucie nie wolno pokazać strony, więc strona (live.js, carPush) podaje
// tylko dane trwającej jazdy, a ekran rysuje iOS z szablonów Apple (CarPlaySceneDelegate.swift).
// setTrip({ json }) – json to napis; wołane przy każdej zmianie i co ok. 30 s w jeździe. Dane zostają w telefonie.
// Na Androidzie jest wtyczka o tej samej nazwie i metodzie, więc strona ma jeden kod dla obu telefonów.

import Capacitor
import WebKit

@objc(EvCarPlugin)
class EvCarPlugin: CAPPlugin, CAPBridgedPlugin {
    let identifier = "EvCarPlugin"
    let jsName = "EvCar"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setTrip", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setApp", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "carState", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "sendRoute", returnType: CAPPluginReturnPromise)
    ]

    override func load() {
        NotificationCenter.default.addObserver(self, selector: #selector(linkChanged), name: CarTripStore.linkChanged, object: nil)
        Task { @MainActor in CarDrive.shared.check() } // trasa z auta mogła trwać, zanim iOS zamknął aplikację
    }
    @objc private func linkChanged() { Task { @MainActor in self.notifyListeners("carState", data: ["connected": CarPlaySceneDelegate.connected]) } }

    /// { connected } – czy telefon jest połączony z CarPlay; każda zmiana przychodzi zdarzeniem „carState”.
    @objc func carState(_ call: CAPPluginCall) { Task { @MainActor in call.resolve(["connected": CarPlaySceneDelegate.connected]) } }

    /// „Wyślij do auta” z planera: sendRoute({ json }), opis pól w CarPlan.sent. Trasa trafia na ekran auta, a Mapy Apple otwierają się
    /// z postojami. Wynik { maps }: czy mapy się otworzyły; trasa na ekranie auta i tak jest.
    @objc func sendRoute(_ call: CAPPluginCall) {
        let json = call.getString("json") ?? ""
        Task { @MainActor in
            guard CarTripStore.startSent(json) else { call.reject("json"); return }
            CarDrive.shared.askNotifications()
            var whole = false
            if #available(iOS 18.4, *) { whole = true }
            guard let u = CarTrip.mapsUrl(CarTripStore.running?.route ?? [], whole: whole).flatMap(URL.init) else { call.resolve(["maps": false]); return }
            UIApplication.shared.open(u) { call.resolve(["maps": $0]) }
        }
    }

    @objc func setTrip(_ call: CAPPluginCall) {
        if let j = call.getString("json"), CarTripStore.save(j) { call.resolve() } else { call.reject("json") }
    }

    /// setApp({ json }) – { lang, price } przy starcie aplikacji i po zmianie ustawień (platform.js, carApp).
    @objc func setApp(_ call: CAPPluginCall) {
        if let j = call.getString("json"), CarTripStore.saveApp(j) { call.resolve() } else { call.reject("json") }
    }
}

/// Okno aplikacji z naszą wtyczką (Capacitor sam znajduje tylko wtyczki z paczek npm).
/// Podgląda też, kiedy strona zapisała coś na koncie (filtry, ceny, auto, gwiazdka), żeby ekran auta miał to od razu, a nie po 15 sekundach.
/// Na Androidzie robi to MainActivity (watchSaves); iOS nie pokazuje zapytań WebView, dlatego mały skrypt w stronie czeka na odpowiedź
/// serwera i daje sam znak, bez treści. Zapytanie idzie bez zmian.
class EvBridgeViewController: CAPBridgeViewController, WKScriptMessageHandler {
    static let watchSaves = """
    (function () {
      var send = window.fetch;
      window.fetch = function (what, how) {
        var answer = send.apply(this, arguments);
        try {
          var method = ((how && how.method) || (what && what.method) || 'GET').toUpperCase();
          var path = new URL((what && what.url) || String(what), location.href).pathname;
          if (method !== 'GET' && path.indexOf('/api/me/') === 0)
            answer.then(function () { window.webkit.messageHandlers.evCarSaved.postMessage(1); }).catch(function () { });
        } catch (e) { }
        return answer;
      };
    })();
    """

    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(EvCarPlugin())
        guard let page = bridge?.webView?.configuration.userContentController else { return }
        page.addUserScript(WKUserScript(source: EvBridgeViewController.watchSaves, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        page.add(self, name: "evCarSaved") // okno żyje tak długo jak aplikacja
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        NotificationCenter.default.post(name: CarTripStore.saved, object: nil)
    }
}
