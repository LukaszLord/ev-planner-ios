// STAN 22.12.2026: szkielet ODŁOŻONY, niekompilowany i niepodpięty do projektu Xcode (co dalej: ev-planner/carplay/STAN-odlozone-2026-12-22.md).
// EV Planner – most między stroną a ekranem auta.
// Wtyczka Capacitora „EvCar”: strona (live.js) woła setTrip({ json: "..." }), a my zapisujemy stan w telefonie.
// Na Androidzie jest wtyczka o tej samej nazwie i metodzie, więc strona ma jeden kod dla obu telefonów.

import Foundation
import Capacitor

@objc(EvCarPlugin)
class EvCarPlugin: CAPPlugin, CAPBridgedPlugin {
    let identifier = "EvCarPlugin"
    let jsName = "EvCar"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "setTrip", returnType: CAPPluginReturnPromise)
    ]

    /// Nowy stan jazdy ze strony. Zły JSON odrzucamy z błędem i zostawiamy poprzedni stan.
    @objc func setTrip(_ call: CAPPluginCall) {
        guard let json = call.getString("json"), CarTrip.parse(json) != nil else {
            call.reject("EvCar.setTrip: nieczytelny stan trasy")
            return
        }
        DispatchQueue.main.async { CarTripStore.save(json) } // ekran auta odświeżamy zawsze na głównym wątku
        call.resolve()
    }
}

/// Okno aplikacji z naszą wtyczką (Capacitor sam znajduje tylko wtyczki z paczek npm).
class EvBridgeViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(EvCarPlugin())
    }
}
