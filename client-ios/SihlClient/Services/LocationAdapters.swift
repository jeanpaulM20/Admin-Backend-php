import Foundation
import CoreLocation
import MapKit

// MARK: - Ortssuche über MapKit

/// Kapselt MKLocalSearchCompleter und MKLocalSearch.
@MainActor
final class MapKitPlaceSearchAdapter: NSObject, PlaceSearchPort, MKLocalSearchCompleterDelegate {
    var onSuggestions: ((String, [PlaceSuggestion]) -> Void)?
    var onFailure: (() -> Void)?

    private let completer = MKLocalSearchCompleter()
    /// Vervollständigungen der zuletzt gelieferten Vorschläge, nach deren id
    private var completions: [Int: MKLocalSearchCompletion] = [:]

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func suggest(query: String, near center: CLLocationCoordinate2D) {
        completer.region = Self.region(around: center)
        completer.queryFragment = query
    }

    func cancel() {
        completer.cancel()
        completer.queryFragment = ""
    }

    func resolve(_ suggestion: PlaceSuggestion) async -> FoundPlace? {
        guard let completion = completions[suggestion.id],
              completion.title == suggestion.title else { return nil }
        let request = MKLocalSearch.Request(completion: completion)
        let response = try? await MKLocalSearch(request: request).start()
        return response?.mapItems.first.map { Self.place($0, fallbackName: suggestion.title) }
    }

    func search(_ query: String, near center: CLLocationCoordinate2D) async -> FoundPlace? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = Self.region(around: center)
        let response = try? await MKLocalSearch(request: request).start()
        return response?.mapItems.first.map { Self.place($0, fallbackName: query) }
    }

    private static func region(around center: CLLocationCoordinate2D) -> MKCoordinateRegion {
        MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 2, longitudeDelta: 2))
    }

    private static func place(_ item: MKMapItem, fallbackName: String) -> FoundPlace {
        // MapKit liefert zu jedem Treffer dessen Ausdehnung als Kreis
        FoundPlace(coordinate: item.placemark.coordinate,
                   name: item.name,
                   locality: item.placemark.locality,
                   radius: (item.placemark.region as? CLCircularRegion)?.radius,
                   fallbackName: fallbackName)
    }

    // MARK: MKLocalSearchCompleterDelegate (Callbacks auf dem Main Thread)

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            let query = completer.queryFragment.trimmingCharacters(in: .whitespaces)
            let top = Array(completer.results.prefix(5))
            completions = Dictionary(uniqueKeysWithValues: top.enumerated().map { ($0, $1) })
            onSuggestions?(query, top.enumerated().map { i, c in
                PlaceSuggestion(id: i, title: c.title, subtitle: c.subtitle)
            })
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { onFailure?() }
    }
}

// MARK: - Einmalige Ortung über CoreLocation

/// Holt genau einen Fix und beendet die Ortung sofort wieder — kein
/// Dauer-GPS beim Betrachten der Karte.
@MainActor
final class CoreLocationOneShotAdapter: NSObject, OneShotLocationPort, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var pending: CheckedContinuation<LocationFix, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var permission: LocationPermission {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: .authorized
        case .denied, .restricted: .denied
        default: .notDetermined
        }
    }

    func locate() async -> LocationFix {
        guard pending == nil else { return .failed }
        switch permission {
        case .denied:
            return .denied
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                pending = continuation
                manager.requestWhenInUseAuthorization()   // Antwort kommt über den Delegate
            }
        case .authorized:
            return await withCheckedContinuation { continuation in
                pending = continuation
                manager.requestLocation()
            }
        }
    }

    private func finish(_ fix: LocationFix) {
        let continuation = pending
        pending = nil
        continuation?.resume(returning: fix)
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.pending != nil else { return }
            switch self.permission {
            case .authorized: manager.requestLocation()
            case .denied: self.finish(.denied)
            case .notDetermined: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coord = locations.last?.coordinate
        Task { @MainActor in
            if let coord { self.finish(.located(coord)) } else { self.finish(.failed) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(.failed) }
    }
}
