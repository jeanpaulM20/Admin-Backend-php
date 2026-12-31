import Foundation

/// Ergebnis der Polar-Anmeldung im Browser-Fenster.
enum PolarAuthOutcome {
    case connected
    case cancelled
    case failed(String)
}
