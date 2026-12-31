import Foundation
import CoreLocation
import Observation

// MARK: - LocationSearchModel (Live-Ortsvorschläge für die Touren-Suche)

/// Liefert während des Tippens Ortsvorschläge (Adressen + Orte, bevorzugt
/// nahe der aktuellen Kartenregion) und löst eine gewählte
/// Vervollständigung in Koordinaten auf.
@MainActor @Observable
final class LocationSearchModel {
    typealias Suggestion = PlaceSuggestion
    typealias Place = FoundPlace

    private(set) var suggestions: [Suggestion] = []
    /// Suchtext, zu dem `suggestions` gehören (leer = keine gültigen)
    @ObservationIgnored private var suggestionsQuery = ""
    /// Zuletzt angefragter Suchtext — spätere Antworten älterer Anfragen verwerfen
    @ObservationIgnored private var currentQuery = ""
    @ObservationIgnored private let places: any PlaceSearchPort

    init(places: (any PlaceSearchPort)? = nil) {
        let places = places ?? Dependencies.current.makePlaceSearch()
        self.places = places
        places.onSuggestions = { [weak self] query, list in
            guard let self else { return }
            // Feld inzwischen geleert oder Text geändert → Antwort verwerfen
            guard !self.currentQuery.isEmpty, query == self.currentQuery else { return }
            self.suggestionsQuery = query
            self.suggestions = list
        }
        places.onFailure = { [weak self] in
            self?.suggestionsQuery = ""
            self?.suggestions = []
        }
    }

    /// Bei jeder Eingabe aufrufen; leerer Text räumt die Vorschläge weg.
    func update(query: String, near center: CLLocationCoordinate2D) {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            // Laufende Anfrage stoppen, sonst tauchen alte Vorschläge wieder auf
            clear()
            return
        }
        currentQuery = trimmed
        places.suggest(query: query, near: center)
    }

    func clear() {
        currentQuery = ""
        suggestionsQuery = ""
        suggestions = []
        places.cancel()
    }

    /// Oberster Vorschlag — nur wenn er zum aktuellen Suchtext gehört
    /// (die „Suchen"-Taste springt sonst zu einem veralteten Ort).
    func topSuggestion(for query: String) -> Suggestion? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed == suggestionsQuery else { return nil }
        return suggestions.first
    }

    /// Vervollständigung in einen Treffer auflösen (nil = nicht auffindbar).
    func resolve(_ suggestion: Suggestion) async -> Place? {
        await places.resolve(suggestion)
    }

    /// Freitext-Suche („Suchen“-Taste ohne gewählten Vorschlag).
    func search(_ query: String, near center: CLLocationCoordinate2D) async -> Place? {
        await places.search(query, near: center)
    }
}
