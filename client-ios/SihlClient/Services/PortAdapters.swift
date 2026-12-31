import CoreLocation
import Foundation
import UIKit

// Die Dienste erfüllen die Schnittstellen aus `Ports/`. Wo ein Dienst seine
// Funktionen statisch anbietet, reicht eine dünne Hülle sie als Instanz weiter.

extension AppointmentService: AppointmentPort {}
extension ChatService: ChatPort {}
extension CreditsService: CreditsPort {}
extension InvoiceService: InvoicePort {}
extension PerformanceService: PerformancePort {}
extension PreferenceService: PreferencePort {}
extension ProfileService: ProfilePort {}
extension PolarAuthSession: PolarAuthPort {}
extension PushNotificationService: PushPort {}
extension SavedRouteRepository: SavedRoutePort {}
extension TrainingPlanService: TrainingPlanPort {}
extension PendingUploadScheduler: PendingUploadPort {}
extension RouteVoice: RouteVoicePort {}
extension BleHeartRateSource: StrapManaging {}

extension TourService: TourPort {
    func demoTours(activity: TourActivity) -> [Tour] { Self.demoTours(activity: activity) }
    func demoDetail(_ id: String) -> TourDetail? { Self.demoDetail(id) }
    func demoPlannedRoute(points: [CLLocationCoordinate2D],
                          activity: RoundtripActivity, roundtrip: Bool) -> TourDetail {
        Self.demoPlannedRoute(points: points, activity: activity, roundtrip: roundtrip)
    }
    func demoRoundtrip(lat: Double, lon: Double, distanceKm: Double,
                       activity: RoundtripActivity) -> TourDetail {
        Self.demoRoundtrip(lat: lat, lon: lon, distanceKm: distanceKm, activity: activity)
    }
}

struct TourAssistantAdapter: TourAssistantPort {
    func send(clientId: String, history: [AssistantMessage]) async throws -> AssistantMessage {
        try await TourAssistantService.send(clientId: clientId, history: history)
    }
    func demoReply(for text: String) -> AssistantMessage { TourAssistantService.demoReply(for: text) }
}

struct GPXAdapter: GPXPort {
    func write(name: String, segments: [[CLLocationCoordinate2D]], elevations: [[Double?]]) -> URL? {
        GPXFile.write(name: name, segments: segments, elevations: elevations)
    }
    func parse(url: URL) -> TourDetail? { GPXFile.parse(url: url) }
}

extension WorkoutPhotoService: WorkoutPhotoPort {
    nonisolated func saveActivePhotoData(_ data: Data, recordingId: String) {
        Self.saveActivePhotoData(data, recordingId: recordingId)
    }
    nonisolated func activePhotoData(recordingId: String?) -> Data? {
        Self.activePhotoData(recordingId: recordingId)
    }
    nonisolated func clearActivePhoto(recordingId: String?) {
        Self.clearActivePhoto(recordingId: recordingId)
    }
    nonisolated func prepare(_ image: UIImage) -> Data? { Self.prepare(image) }
}

extension WorkoutUploadService: WorkoutUploadPort {
    func classify(_ error: Error) -> Failure { Self.classify(error) }
}

extension TokenImageStore: ImagePort {
    nonisolated func exerciseImageURL(exerciseId: Int) -> String {
        Self.exerciseImageURL(exerciseId: exerciseId)
    }
}

struct EventStreamAdapter: EventStreamPort {
    func events(channel: String, token: String) -> AsyncStream<String> {
        SSEClient.events(channel: channel, token: token)
    }
}

/// Echte Sensoren auf dem Gerät, simulierte im Simulator und im Demo-Modus.
@MainActor
struct SensorAdapter: SensorPort {
    func makeHeartRateSource(simulated: Bool) -> HeartRateSource {
        simulated ? SimulatedHeartRateSource() : BleHeartRateSource()
    }
    func makeLocationSource(simulated: Bool) -> LocationSource {
        simulated ? SimulatedLocationSource() : CoreLocationSource()
    }
    var savedStraps: [SavedStrap] { SavedStraps.all }
}

/// Sitzung: Anmeldung am Backend, Token im Schlüsselbund, Aufräumen.
struct SessionAdapter: SessionPort {
    private static let tokenKey = "auth_token"
    private let auth = AuthService()

    func login(email: String, password: String) async throws -> AuthToken {
        try await auth.login(email: email, password: password)
    }
    func storedToken() -> String? { KeychainStore.get(Self.tokenKey) }
    func storeToken(_ token: String?) { KeychainStore.set(token, for: Self.tokenKey) }
    func setActiveToken(_ token: String?) { APIClient.shared.setToken(token) }
    func fetchClientId() async -> String? {
        guard let obj = try? await APIClient.shared.getJSONObject("api/client/me") else { return nil }
        return (obj["id"] as? String) ?? (obj["id"] as? Int).map(String.init)
    }
    func beforeTokenRemoval(clientId: String?) async {
        await SessionCleanup.beforeTokenRemoval(clientId: clientId)
    }
    func afterTokenRemoval() async { await SessionCleanup.afterTokenRemoval() }
}

extension LibreRepository: LibrePort {
    nonisolated func purgeStoredData() { LibreStorageService().purgeIfPresent() }
}
