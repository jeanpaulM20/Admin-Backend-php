import CoreLocation
import Foundation

/// Anwendungsfälle rund um Touren: suchen, Details, Rundtouren, Routenplaner,
/// gespeicherte Routen, Touren-Assistent und GPX-Dateien.
@MainActor
struct TourUseCases {
    private let deps: Dependencies

    init(deps: Dependencies? = nil) { self.deps = deps ?? .current }

    func tours(clientId: String, lat: Double, lon: Double,
               radiusKm: Double, activity: TourActivity) async throws -> [Tour] {
        try await deps.tours.tours(clientId: clientId, lat: lat, lon: lon,
                                   radiusKm: radiusKm, activity: activity)
    }

    func detail(clientId: String, tourId: String) async throws -> TourDetail? {
        try await deps.tours.detail(clientId: clientId, tourId: tourId)
    }

    func roundtrip(clientId: String, lat: Double, lon: Double,
                   distanceKm: Double, activity: RoundtripActivity) async throws -> TourDetail? {
        try await deps.tours.roundtrip(clientId: clientId, lat: lat, lon: lon,
                                       distanceKm: distanceKm, activity: activity)
    }

    /// Wirft `UnreachableRoutePoint`, wenn ein einzelner Punkt nicht erreichbar ist.
    func plannedRoute(clientId: String, points: [CLLocationCoordinate2D],
                      activity: RoundtripActivity, roundtrip: Bool) async throws -> PlannedRoute? {
        try await deps.tours.plannedRoute(clientId: clientId, points: points,
                                          activity: activity, roundtrip: roundtrip)
    }

    // MARK: Demo-Modus

    func demoTours(activity: TourActivity) -> [Tour] { deps.tours.demoTours(activity: activity) }
    func demoDetail(_ id: String) -> TourDetail? { deps.tours.demoDetail(id) }
    func demoPlannedRoute(points: [CLLocationCoordinate2D],
                          activity: RoundtripActivity, roundtrip: Bool) -> TourDetail {
        deps.tours.demoPlannedRoute(points: points, activity: activity, roundtrip: roundtrip)
    }
    func demoRoundtrip(lat: Double, lon: Double, distanceKm: Double,
                       activity: RoundtripActivity) -> TourDetail {
        deps.tours.demoRoundtrip(lat: lat, lon: lon, distanceKm: distanceKm, activity: activity)
    }

    // MARK: Gespeicherte Routen

    func savedRoutes(clientId: String?, isDemo: Bool) -> SavedRouteUseCases {
        SavedRouteUseCases(store: deps.makeSavedRoutes(clientId, isDemo))
    }

    // MARK: Touren-Assistent

    func assistantReply(clientId: String, history: [AssistantMessage]) async throws -> AssistantMessage {
        try await deps.tourAssistant.send(clientId: clientId, history: history)
    }
    func demoAssistantReply(for text: String) -> AssistantMessage {
        deps.tourAssistant.demoReply(for: text)
    }

    // MARK: GPX

    func writeGPX(name: String, segments: [[CLLocationCoordinate2D]], elevations: [[Double?]]) -> URL? {
        deps.gpx.write(name: name, segments: segments, elevations: elevations)
    }
    func readGPX(url: URL) -> TourDetail? { deps.gpx.parse(url: url) }
}

/// Gespeicherte Routen eines Kontos.
@MainActor
struct SavedRouteUseCases {
    fileprivate let store: any SavedRoutePort

    func list() async throws -> [SavedRoute] { try await store.list() }
    func detail(_ route: SavedRoute) async throws -> TourDetail? { try await store.detail(route) }
    func save(name: String, points: [CLLocationCoordinate2D], activity: RoundtripActivity,
              roundtrip: Bool, replacing id: Int? = nil) async throws -> SavedRoute? {
        try await store.save(name: name, points: points, activity: activity,
                             roundtrip: roundtrip, replacing: id)
    }
    func rename(_ route: SavedRoute, to name: String) async throws -> SavedRoute? {
        try await store.rename(route, to: name)
    }
    func delete(_ route: SavedRoute) async throws { try await store.delete(route) }
}
