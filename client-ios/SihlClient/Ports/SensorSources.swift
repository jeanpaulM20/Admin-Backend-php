import Foundation
import CoreLocation

/// Quelle für Herzfrequenz-Daten — echter BLE-Gurt oder Simulation (Demo/Simulator).
@MainActor
protocol HeartRateSource: AnyObject {
    var onSample: ((Int) -> Void)? { get set }
    var onStateChange: ((HeartRateSourceState) -> Void)? { get set }
    func start()
    func stop()
}

/// Quelle für Standortdaten — echtes GPS oder Simulation (Demo/Simulator).
@MainActor
protocol LocationSource: AnyObject {
    var onPoint: ((TrackPoint) -> Void)? { get set }
    var onStateChange: ((LocationSourceState) -> Void)? { get set }
    /// Blickrichtung in Grad (0 = Nord) — Kompass bzw. Bewegungsrichtung.
    var onHeading: ((Double) -> Void)? { get set }
    func start()
    func stop()
}
