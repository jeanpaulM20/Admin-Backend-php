import Foundation
import CoreLocation
import Observation

/// Einmalige Standortabfrage für die Touren-Karte („Wo bin ich?").
/// Bewusst getrennt von den kontinuierlichen Quellen der Aufzeichnung:
/// Hier wird nur ein einziger Fix geholt und die Ortung sofort wieder
/// beendet — kein Dauer-GPS beim Betrachten der Karte.
@MainActor @Observable
final class OneShotLocator {
    typealias Outcome = LocationFix

    @ObservationIgnored private let location: any OneShotLocationPort
    private(set) var isLocating = false

    var isAuthorized: Bool { location.permission == .authorized }
    var isDenied: Bool { location.permission == .denied }

    init(location: (any OneShotLocationPort)? = nil) {
        self.location = location ?? Dependencies.current.makeOneShotLocation()
    }

    /// Fragt bei Bedarf die Berechtigung an und liefert genau einen Fix.
    func locate(_ completion: @escaping (Outcome) -> Void) {
        guard !isLocating else { return }
        isLocating = true
        Task {
            let outcome = await location.locate()
            isLocating = false
            completion(outcome)
        }
    }
}
