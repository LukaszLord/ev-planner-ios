// EV Planner – CarPlay: jazda trasą z auta (albo wysłaną z telefonu) trwa także wtedy, gdy na ekranie auta są Mapy Apple, a telefon ma
// zgaszony ekran (jak w Android Auto 1.1.6: DriveService.java, CarSpeaker.java). Czyta GPS, liczy kilometry i baterię (CarTripStore.moved)
// i mówi o ładowaniu i baterii (CarVoice, CarBattery). Kończy się sama na mecie, po „Zakończ” i gdy telefon zaczyna własną jazdę ze śledzeniem.
// Praca w tle: „location” i „audio” w Info.plist, te same, których używa jazda ze śledzeniem w telefonie.

import AVFoundation
import CoreLocation
import UserNotifications

@MainActor
final class CarDrive: NSObject, CLLocationManagerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = CarDrive()
    /// Mniej dokładna pozycja (np. z sieci) nie nadaje się do „za kilometr”.
    private static let maxErrorM = 100.0
    private static let note = "evp-auto"

    let link = CarLink { path, method, body in await CarApi.ask(path, method: method, body: body) }
    private let gps = CLLocationManager()
    private let tts = AVSpeechSynthesizer()
    private var voice = CarVoice(), on = false, talking = 0
    private var text: CarText { CarText(CarTripStore.lang) }

    private override init() {
        super.init()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyBest
        gps.activityType = .automotiveNavigation
        gps.pausesLocationUpdatesAutomatically = false // przy ładowarce auto stoi, a czas ładowania ma płynąć
        tts.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(check), name: CarTripStore.changed, object: nil)
    }

    /// Wołać przy każdej okazji: gdy trasy z auta nie ma albo jazda już trwa, nic się nie dzieje. GPS w tle iOS pozwala zacząć tylko
    /// wtedy, gdy EV Planner coś pokazuje (w telefonie albo na ekranie auta).
    @objc func check() {
        let go = CarTripStore.running?.own == true && [.authorizedAlways, .authorizedWhenInUse].contains(gps.authorizationStatus)
        guard go != on else { return }
        on = go
        if go {
            gps.allowsBackgroundLocationUpdates = true
            gps.startUpdatingLocation()
            tell(nil)
        } else { gps.stopUpdatingLocation() }
    }

    private func got(_ l: CLLocation) {
        guard on, 0...CarDrive.maxErrorM ~= l.horizontalAccuracy, -l.timestamp.timeIntervalSinceNow < 60 else { return }
        let kmh = l.speed >= 0 ? l.speed * 3.6 : nil
        CarTripStore.moved(l.coordinate.latitude, l.coordinate.longitude, kmh: kmh) // na mecie wyłącza GPS (check), zdanie o mecie pada niżej
        tell(kmh)
        occupied()
        let n = CarTripStore.trips, key = CarTripStore.carKey
        Task { if let r = await link.tick(trip: n, key: key, now: CarTrip.nowMs()), n == CarTripStore.trips { CarTripStore.reading(r.soc, at: r.at) } }
    }

    private func tell(_ kmh: Double?) {
        for s in voice.at(CarTripStore.last, trip: CarTripStore.trips, text, kmh: kmh, now: CarTrip.nowMs()) { say(s) }
        for s in CarTripStore.advice(text) { say(s, important: true) }
    }

    /// Kilka kilometrów przed postojem: czy ładowarka jest wolna.
    private func occupied() {
        guard let n = voice.toCheck(CarTripStore.running) else { return }
        Task { if let s = await CarApi.byIds([n.id]), on, let bad = CarVoice.trouble(n, s.first { $0.id == n.id }, text) { say(bad, important: true) } }
    }

    // ---------------- głos i powiadomienie ----------------

    /// Głos, a przy ważnych zdaniach (i zawsze przy wyciszonym głosie) także powiadomienie na ekranie auta. Zwykłych zdań w powiadomieniach
    /// nie powtarzamy: Apple każe używać ich w aucie oszczędnie.
    private func say(_ s: String, important: Bool = false) {
        let loud = CarTripStore.voice
        if loud { speak(s) }
        if important || !loud { notify(s) }
    }

    /// Muzyka cichnie na czas zdania, a nie staje. W czasie rozmowy telefonicznej iOS odmawia głosu i zdanie zostaje tylko na ekranie.
    private func speak(_ s: String) {
        let a = AVAudioSession.sharedInstance()
        do {
            try a.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try a.setActive(true)
        } catch { return }
        let u = AVSpeechUtterance(string: s)
        u.voice = AVSpeechSynthesisVoice(language: ["en": "en-GB", "uk": "uk-UA"][text.lang] ?? "\(text.lang)-\(text.lang.uppercased())") // bez głosu dla języka: domyślny telefonu
        talking += 1
        tts.speak(u)
    }
    private func ended() {
        talking = max(0, talking - 1)
        if talking == 0 { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
    nonisolated func speechSynthesizer(_ t: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.ended() } }
    nonisolated func speechSynthesizer(_ t: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.ended() } }

    /// Zgoda na powiadomienia także na ekranie auta. Pytamy tylko wtedy, gdy kierowca właśnie wysłał trasę z telefonu, nigdy z ekranu auta.
    func askNotifications() {
        let c = UNUserNotificationCenter.current()
        c.setNotificationCategories([UNNotificationCategory(identifier: CarDrive.note, actions: [], intentIdentifiers: [], options: .allowInCarPlay)])
        c.requestAuthorization(options: [.alert, .sound, .carPlay]) { _, _ in }
    }
    private func notify(_ s: String) {
        let n = UNMutableNotificationContent()
        n.title = "EV Planner"; n.body = s; n.categoryIdentifier = CarDrive.note // bez dźwięku, bo zdanie i tak słychać
        // jeden stały numer: nowe zdanie zastępuje poprzednie. Bez zgody iOS po prostu nic nie pokaże
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: CarDrive.note, content: n, trigger: nil))
    }

    // ---------------- GPS ----------------

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { Task { @MainActor in for x in l { self.got(x) } } }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { } // np. tunel: czekamy dalej
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { Task { @MainActor in self.check() } }
}
