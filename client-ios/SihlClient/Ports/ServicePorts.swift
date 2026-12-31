import CoreLocation
import Foundation
import UIKit
import UserNotifications

// Schnittstellen (Ports) der Anwendungsschicht.
//
// ViewModels und Anwendungsfälle kennen nur diese Protokolle. Die konkreten
// Dienste (`Services/`, `Networking/`) erfüllen sie; verdrahtet wird einzig
// in `App/CompositionRoot.swift`. So lassen sich ViewModels mit Attrappen
// testen, ohne Netzwerk und ohne Gerät.

protocol AppointmentPort {
    func getCalendarData(clientId: String) async throws -> CalendarData
    func getStartData(clientId: String) async throws -> StartData
    func bookAppointment(clientId: String, trainerId: String, trainingTypeId: String,
                         date: String, starttime: String, locationId: String?,
                         duration: Int) async throws
    func icsData(appointmentId: String) async throws -> Data
    func cancelAppointment(clientId: String, appointmentId: String) async throws -> [String: Any]?
}

protocol ChatPort {
    func getConversations(clientId: String) async throws -> [ChatConversation]
    func getMessages(clientId: String, trainerId: String) async throws -> [ChatMessage]
    func sendMessage(clientId: String, trainerId: String, text: String) async throws -> ChatMessage?
    func markAsRead(clientId: String, trainerId: String) async throws
    func getReviews(clientId: String) async throws -> [[String: Any]]
    func getPerformanceTests(clientId: String) async throws -> [PerformanceTestEntry]
}

protocol CreditsPort {
    func listClientCredits(clientId: String) async throws -> [ClientCredit]
    func listPackages() async throws -> [CreditPackage]
    func purchasePackage(clientId: String, packageId: String) async throws -> (success: Bool, message: String)
}

protocol InvoicePort {
    func fetchQrBill(invoiceNumber: String) async throws -> Data?
}

protocol PerformancePort {
    func getPerformanceData(clientId: String) async throws -> [PerformanceSection]
    func getMetrics(clientId: String) async throws -> [PerformanceSection]
    func getReviews(clientId: String) async throws -> [TrainingReview]
    func getTrack(clientId: String, reviewId: String) async throws -> [GeoPoint]
}

protocol PreferencePort {
    func getPreferences(clientId: String) async throws -> [String: String?]
    func savePreferences(clientId: String, prefs: [String: String?]) async throws
}

protocol ProfilePort {
    func getProfile(clientId: String) async throws -> ProfileData
    func getProfileMetrics(clientId: String) async throws -> [String: Any]
    func getInvoices(clientId: String) async throws -> [Invoice]
    func getFiles(clientId: String) async throws -> [ClientFile]
    func downloadFile(_ file: ClientFile) async throws -> URL
    func getPolarStatus(clientId: String) async throws -> PolarStatus
    func syncPolar(clientId: String) async throws -> String
    func disconnectPolar(clientId: String) async throws
}

/// Polar-Anmeldung im Browser-Fenster des Systems.
@MainActor
protocol PolarAuthPort {
    func start(url: URL) async -> PolarAuthOutcome
}

protocol PushPort {
    func authorizationStatus() async -> UNAuthorizationStatus
    var isEnabled: Bool { get async }
    func requestAndRegister(clientId: String) async -> Bool
    func configure(clientId: String) async
    func updateDeviceToken(_ data: Data) async
    func disable(clientId: String) async
}

protocol TourPort {
    func tours(clientId: String, lat: Double, lon: Double,
               radiusKm: Double, activity: TourActivity) async throws -> [Tour]
    func detail(clientId: String, tourId: String) async throws -> TourDetail?
    func roundtrip(clientId: String, lat: Double, lon: Double,
                   distanceKm: Double, activity: RoundtripActivity) async throws -> TourDetail?
    /// Wirft `UnreachableRoutePoint`, wenn ein einzelner Punkt nicht erreichbar ist.
    func plannedRoute(clientId: String, points: [CLLocationCoordinate2D],
                      activity: RoundtripActivity, roundtrip: Bool) async throws -> PlannedRoute?

    // Demo-Modus: gleiche Abfragen ohne Backend
    func demoTours(activity: TourActivity) -> [Tour]
    func demoDetail(_ id: String) -> TourDetail?
    func demoPlannedRoute(points: [CLLocationCoordinate2D],
                          activity: RoundtripActivity, roundtrip: Bool) -> TourDetail
    func demoRoundtrip(lat: Double, lon: Double, distanceKm: Double,
                       activity: RoundtripActivity) -> TourDetail
}

/// Gespeicherte Routen eines Kontos (im Demo-Modus nur im Arbeitsspeicher).
protocol SavedRoutePort {
    func list() async throws -> [SavedRoute]
    func detail(_ route: SavedRoute) async throws -> TourDetail?
    func save(name: String, points: [CLLocationCoordinate2D], activity: RoundtripActivity,
              roundtrip: Bool, replacing id: Int?) async throws -> SavedRoute?
    func rename(_ route: SavedRoute, to name: String) async throws -> SavedRoute?
    func delete(_ route: SavedRoute) async throws
}

protocol TourAssistantPort {
    func send(clientId: String, history: [AssistantMessage]) async throws -> AssistantMessage
    func demoReply(for text: String) -> AssistantMessage
}

/// GPX-Dateien schreiben und lesen.
protocol GPXPort {
    func write(name: String, segments: [[CLLocationCoordinate2D]], elevations: [[Double?]]) -> URL?
    func parse(url: URL) -> TourDetail?
}

protocol TrainingPlanPort {
    func listPlans() async throws -> [ClientTrainingPlan]
    func getPlan(_ id: Int) async throws -> ClientTrainingPlan
    func getSubscription(clientId: String) async throws -> SubscriptionStatus
    func listExercises() async throws -> [String: Int]
    func toggleLike(planId: Int, exerciseKey: String, type: String) async throws -> [String: String]
    func getComments(planId: Int, exerciseKey: String?) async throws -> [[String: Any]]
    func getCommentCounts(planId: Int) async throws -> [String: Int]
    func sendComment(planId: Int, text: String, exerciseKey: String?) async throws
    func deleteComment(commentId: Int) async throws
}

/// Trainingsfotos: Server-Galerie und das Foto der laufenden Aufzeichnung.
protocol WorkoutPhotoPort {
    func upload(clientId: String, reviewId: Int, image: UIImage) async throws
    func list(clientId: String, activity: WorkoutActivity?, reviewId: Int?) async throws -> [WorkoutPhoto]
    func image(clientId: String, photoId: Int) async -> UIImage?
    func delete(clientId: String, photoId: Int) async throws

    func saveActivePhotoData(_ data: Data, recordingId: String)
    func activePhotoData(recordingId: String?) -> Data?
    func clearActivePhoto(recordingId: String?)
    func prepare(_ image: UIImage) -> Data?
}

/// Training hochladen und, wenn das nicht geht, zum Nachreichen einreihen.
protocol WorkoutUploadPort {
    func upload(_ payload: WorkoutPayload) async throws -> Int?
    func classify(_ error: Error) -> WorkoutUploadFailure
    func queue(_ payload: WorkoutPayload) -> Bool
    func cancelPendingPhoto(reviewId: Int)
    func stashPhoto(_ data: Data) -> String
    func queuePhoto(clientId: String, reviewId: Int, photoFile: String)
}

/// Reicht eingereihte Trainings nach: beim Start, im Vordergrund, bei Netz.
@MainActor
protocol PendingUploadPort: AnyObject {
    var clientIdProvider: @MainActor () -> String? { get set }
    func startMonitoring()
    func trigger(delay: Duration)
}

/// Token-geschützte Bilder (Übungsbilder) samt Zwischenspeicher.
protocol ImagePort {
    func exerciseImageURL(exerciseId: Int) -> String
    func cached(_ url: String, maxPixel: Int?) -> UIImage?
    func image(for url: String, token: String?, maxPixel: Int?) async -> UIImage?
}

/// Server-Ereignisse eines Kanals (neue Nachricht, geänderter Plan).
protocol EventStreamPort {
    func events(channel: String, token: String) -> AsyncStream<String>
}

/// Gesprochene Abbiegehinweise.
@MainActor
protocol RouteVoicePort: AnyObject {
    var isEnabled: Bool { get set }
    func speak(_ text: String)
    func stop()
}

/// Herzfrequenz- und Standortquellen — echt oder simuliert (Demo, Simulator).
@MainActor
protocol SensorPort {
    func makeHeartRateSource(simulated: Bool) -> HeartRateSource
    func makeLocationSource(simulated: Bool) -> LocationSource
    var savedStraps: [SavedStrap] { get }
}

/// Zusatz der echten Gurt-Quelle: Sensoren suchen, hinzufügen, entfernen.
@MainActor
protocol StrapManaging: HeartRateSource {
    var connectedId: UUID? { get }
    var onStrapsChange: (([DiscoveredStrap]) -> Void)? { get set }
    func startDiscovery()
    func add(_ id: UUID)
    func remove(_ id: UUID)
}

/// Sitzung: anmelden, Token halten, beim Abmelden aufräumen.
protocol SessionPort {
    func login(email: String, password: String) async throws -> AuthToken
    /// Dauerhaft gespeichertes Token (Schlüsselbund).
    func storedToken() -> String?
    func storeToken(_ token: String?)
    /// Token, das die Netzwerkschicht ab jetzt mitsendet.
    func setActiveToken(_ token: String?)
    /// Kunden-ID der laufenden Sitzung vom Server, falls lokal verloren.
    func fetchClientId() async -> String?
    /// Schritte, die noch die gültige Sitzung brauchen (Push abmelden).
    func beforeTokenRemoval(clientId: String?) async
    /// Lokale Spuren des Kontos entfernen.
    func afterTokenRemoval() async
}

/// FreeStyle Libre (Blutzucker) — in Version 3.0 ausgeblendet.
protocol LibrePort {
    var isLoggedIn: Bool { get async }
    func login(email: String, password: String, region: LibreRegion) async throws
    func logout() async
    func getReadings(forceRefresh: Bool) async -> LibreResult
    /// Entfernt gespeicherte Libre-Daten bisheriger Tester.
    func purgeStoredData()
}
