import Foundation
import CoreLocation

/// Ortssuche: Vorschläge während des Tippens und Auflösen in Koordinaten.
@MainActor
protocol PlaceSearchPort: AnyObject {
    /// Neue Vorschläge samt dem Suchtext, zu dem sie gehören.
    var onSuggestions: ((_ query: String, _ suggestions: [PlaceSuggestion]) -> Void)? { get set }
    var onFailure: (() -> Void)? { get set }

    /// Vorschläge zu `query` anfordern, bevorzugt nahe `center`.
    func suggest(query: String, near center: CLLocationCoordinate2D)
    /// Laufende Anfrage abbrechen. Zuletzt gelieferte Vorschläge bleiben auflösbar.
    func cancel()
    /// Vorschlag in einen Treffer auflösen (nil = nicht auffindbar).
    func resolve(_ suggestion: PlaceSuggestion) async -> FoundPlace?
    /// Freitext-Suche.
    func search(_ query: String, near center: CLLocationCoordinate2D) async -> FoundPlace?
}

/// Einmalige Standortabfrage: ein Fix, dann ist die Ortung wieder aus.
@MainActor
protocol OneShotLocationPort: AnyObject {
    var permission: LocationPermission { get }
    /// Fragt bei Bedarf die Berechtigung an und liefert genau einen Fix.
    func locate() async -> LocationFix
}
