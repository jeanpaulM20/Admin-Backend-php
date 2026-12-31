import Foundation
import CoreLocation

/// Ortsvorschlag während des Tippens in der Touren-Suche.
struct PlaceSuggestion: Identifiable {
    let id: Int
    let title: String
    let subtitle: String
}

/// Aufgelöster Suchtreffer: exakte Koordinate, Anzeigename und ein zur
/// Grösse des Treffers passender Kartenausschnitt (Adresse/POI ≈ 1 km,
/// Ortschaft so weit, dass sie ganz sichtbar ist).
struct FoundPlace {
    let coordinate: CLLocationCoordinate2D
    let name: String
    /// Kartenausschnitt in Grad (Breite = Länge).
    let span: Double

    /// - Parameters:
    ///   - name: Name des Treffers, falls der Kartendienst einen liefert
    ///   - locality: Ortschaft, in der der Treffer liegt
    ///   - radius: Ausdehnung des Treffers in Metern (Hausnummer ≈ 50 m,
    ///     Ortschaft einige Kilometer)
    init(coordinate: CLLocationCoordinate2D, name: String?, locality: String?,
         radius: Double?, fallbackName: String) {
        self.coordinate = coordinate
        // Ortschaft anhängen („Bahnhofstrasse 1, Kilchberg“) — so ist
        // sofort sichtbar, in welchem Ort der Treffer liegt
        let base = name ?? fallbackName
        if let town = locality, !base.localizedCaseInsensitiveContains(town) {
            self.name = "\(base), \(town)"
        } else {
            self.name = base
        }
        // Obergrenze 0.8° (≈ 90 km): Täler und Kantone bleiben ganz
        // sichtbar, ein Land zoomt nicht ins Leere
        span = min(max((radius ?? 300) * 2.8 / 111_000, 0.008), 0.8)
    }
}

/// Ergebnis einer einmaligen Standortabfrage.
enum LocationFix {
    case located(CLLocationCoordinate2D), denied, failed
}

/// Stand der Standort-Berechtigung.
enum LocationPermission {
    case notDetermined, authorized, denied
}
