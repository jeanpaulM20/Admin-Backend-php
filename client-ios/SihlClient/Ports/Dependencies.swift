import Foundation

/// Alle Abhängigkeiten der Anwendungsschicht, als Schnittstellen.
///
/// Befüllt wird der Behälter einzig in `App/CompositionRoot.swift`
/// (`Dependencies.live`). ViewModels und Anwendungsfälle nehmen ihn im
/// Initialisierer entgegen — in Tests mit Attrappen, in der App ohne
/// Argument (dann gilt `Dependencies.current`).
@MainActor
struct Dependencies {
    var session: any SessionPort
    var appointments: any AppointmentPort
    var chat: any ChatPort
    var credits: any CreditsPort
    var invoices: any InvoicePort
    var performance: any PerformancePort
    var profile: any ProfilePort
    var push: any PushPort
    var tours: any TourPort
    var tourAssistant: any TourAssistantPort
    var gpx: any GPXPort
    var trainingPlans: any TrainingPlanPort
    var workoutPhotos: any WorkoutPhotoPort
    var workoutUploads: any WorkoutUploadPort
    var pendingUploads: any PendingUploadPort
    var images: any ImagePort
    var events: any EventStreamPort
    var voice: any RouteVoicePort
    var sensors: any SensorPort

    // Je Aufruf eine frische Instanz: diese Dienste halten Zustand, der
    // nicht über Konten oder Bildschirme hinweg geteilt werden darf.
    var makePreferences: () -> any PreferencePort
    var makePolarAuth: @MainActor () -> any PolarAuthPort
    var makeSavedRoutes: (_ clientId: String?, _ isDemo: Bool) -> any SavedRoutePort
    var makeLibre: () -> any LibrePort
    var makePlaceSearch: @MainActor () -> any PlaceSearchPort
    var makeOneShotLocation: @MainActor () -> any OneShotLocationPort
}
