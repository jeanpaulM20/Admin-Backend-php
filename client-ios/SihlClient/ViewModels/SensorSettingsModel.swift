import Foundation
import Observation

/// Hält die Sensor-Quellen für die Einstellungsseite. Bewusst eigenständig:
/// Die gespeicherten Sensoren gehören zum Gerät, nicht zu einer einzelnen
/// Aufzeichnung — der Recorder verbindet sich beim Training nur mit ihnen.
@Observable
final class SensorSettingsModel {
    private(set) var hrState: HeartRateSourceState = .idle
    private(set) var currentHR: Int?
    private(set) var gpsState: LocationSourceState = .idle
    /// Gurte in Reichweite, stärkstes Signal zuerst
    private(set) var straps: [DiscoveredStrap] = []
    /// Suche nach neuen Sensoren offen (Liste „In Reichweite")
    private(set) var isAdding = false
    private(set) var saved: [SavedStrap]
    /// Gerade verbundener gespeicherter Sensor
    private(set) var connectedId: UUID?

    @ObservationIgnored private var hrSource: HeartRateSource?
    @ObservationIgnored private var gpsSource: LocationSource?
    @ObservationIgnored private let workouts: WorkoutUseCases

    @MainActor
    init(workouts: WorkoutUseCases? = nil) {
        let workouts = workouts ?? WorkoutUseCases()
        self.workouts = workouts
        saved = workouts.savedStraps
    }

    /// Gurte in Reichweite, die noch nicht gespeichert sind
    var newStraps: [DiscoveredStrap] {
        let ids = Set(saved.map(\.id))
        return straps.filter { !ids.contains($0.id) }
    }

    @MainActor
    func start(demo: Bool) {
        guard hrSource == nil else { return }
        let hr = workouts.makeSettingsHeartRateSource(demo: demo)
        hr.onStateChange = { [weak self] state in
            guard let self else { return }
            self.hrState = state
            self.connectedId = (self.hrSource as? StrapManaging)?.connectedId
            if !state.isConnected { self.currentHR = nil }
            self.saved = self.workouts.savedStraps   // Name/zuletzt verbunden nachführen
        }
        hr.onSample = { [weak self] bpm in self?.currentHR = bpm }
        (hr as? StrapManaging)?.onStrapsChange = { [weak self] list in
            guard let self else { return }
            self.straps = list
            self.saved = self.workouts.savedStraps   // nachgelesene Seriennummer zeigen
        }
        hrSource = hr

        let gps = workouts.makeSettingsLocationSource(demo: demo)
        gps.onStateChange = { [weak self] state in self?.gpsState = state }
        gpsSource = gps
        gps.start()

        // Gespeicherte Sensoren gleich verbinden, damit Status und Puls
        // sichtbar sind (Demo: simulierter Gurt)
        if demo {
            hr.start()
        } else if !saved.isEmpty {
            (hr as? StrapManaging)?.startDiscovery()
        }
    }

    /// Liste „In Reichweite" öffnen, um einen neuen Sensor hinzuzufügen.
    @MainActor
    func beginAdding() {
        isAdding = true
        (hrSource as? StrapManaging)?.startDiscovery()
    }

    @MainActor
    func endAdding() { isAdding = false }

    @MainActor
    func add(_ strap: DiscoveredStrap) {
        (hrSource as? StrapManaging)?.add(strap.id)
        saved = workouts.savedStraps
        isAdding = false
    }

    @MainActor
    func remove(_ strap: SavedStrap) {
        (hrSource as? StrapManaging)?.remove(strap.id)
        if connectedId == strap.id { connectedId = nil; currentHR = nil }
        saved = workouts.savedStraps
    }

    /// Beim Verlassen der Seite alles freigeben — sonst konkurriert die
    /// Einstellungsseite mit der Aufzeichnung um denselben Gurt.
    @MainActor
    func stop() {
        hrSource?.stop()
        gpsSource?.stop()
        hrSource = nil
        gpsSource = nil
        hrState = .idle
        gpsState = .idle
        currentHR = nil
        connectedId = nil
        straps = []
        isAdding = false
    }
}
