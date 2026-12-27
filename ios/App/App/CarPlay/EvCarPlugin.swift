// EV Planner – CarPlay: most strona → ekran auta. W aucie nie wolno pokazać strony, więc strona (live.js, carPush) podaje
// tylko dane trwającej jazdy, a ekran rysuje iOS z szablonów Apple (CarPlaySceneDelegate.swift).
// setTrip({ json }) – json to napis; wołane przy każdej zmianie i co ok. 30 s w jeździe. Dane zostają w telefonie.
// Na Androidzie jest wtyczka o tej samej nazwie i metodzie, więc strona ma jeden kod dla obu telefonów.

import Capacitor

@objc(EvCarPlugin)
class EvCarPlugin: CAPPlugin, CAPBridgedPlugin {
    let identifier = "EvCarPlugin"
    let jsName = "EvCar"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setTrip", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setApp", returnType: CAPPluginReturnPromise)
    ]

    @objc func setTrip(_ call: CAPPluginCall) {
        if let j = call.getString("json"), CarTripStore.save(j) { call.resolve() } else { call.reject("json") }
    }

    /// setApp({ json }) – { lang, price } przy starcie aplikacji i po zmianie ustawień (platform.js, carApp).
    @objc func setApp(_ call: CAPPluginCall) {
        if let j = call.getString("json"), CarTripStore.saveApp(j) { call.resolve() } else { call.reject("json") }
    }
}

/// Okno aplikacji z naszą wtyczką (Capacitor sam znajduje tylko wtyczki z paczek npm).
class EvBridgeViewController: CAPBridgeViewController {
    override func capacitorDidLoad() { bridge?.registerPluginInstance(EvCarPlugin()) }
}
