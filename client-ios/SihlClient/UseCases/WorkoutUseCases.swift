import CoreLocation
import Foundation
import UIKit

/// Anwendungsfälle der Aufzeichnung: Training speichern (mit Nachreichen bei
/// Fehlern), Trainingsfotos, Route eines Trainings, Sensoren, Sprachhinweise.
@MainActor
struct WorkoutUseCases {
    private let deps: Dependencies

    init(deps: Dependencies? = nil) { self.deps = deps ?? .current }

    // MARK: Training speichern

    typealias Payload = WorkoutPayload

    /// Warum ein Training nicht sofort gespeichert, sondern eingereiht wurde.
    enum QueueReason {
        case noNetwork, serverUnreachable, sessionExpired, forbidden
        /// Der Server nahm an, lieferte aber keine id — ein Foto wäre nicht zuordenbar.
        case missingId
    }

    enum SaveOutcome {
        /// Gespeichert, Foto (falls vorhanden) hochgeladen oder eingereiht.
        case saved
        /// Auf dem Gerät gesichert, wird automatisch nachgereicht.
        case queued(QueueReason)
        /// Vom Server endgültig abgelehnt — die Aufzeichnung bleibt liegen.
        case rejected(String)
        /// Weder gespeichert noch eingereiht — die Aufzeichnung bleibt liegen.
        case notQueued
    }

    /// Speichert ein Training samt Foto. Bei vorübergehenden Fehlern wandern
    /// Training UND Foto in die Warteschlange; das Backend dedupliziert über
    /// die Aufzeichnungs-ID, Nachreichen ist also gefahrlos. Ist das Training
    /// gespeichert oder eingereiht, werden Sicherungskopie und Foto der
    /// Aufzeichnung entfernt.
    func save(_ payload: Payload, photoData: Data?, recordingId: String?) async -> SaveOutcome {
        let reviewId: Int?
        do {
            reviewId = try await deps.workoutUploads.upload(payload)
        } catch {
            switch deps.workoutUploads.classify(error) {
            case .rejected(let reason):
                return .rejected(reason)
            case .transient:
                return enqueue(payload, photoData, recordingId,
                               reason: error is URLError ? .noNetwork : .serverUnreachable)
            case .sessionExpired:
                return enqueue(payload, photoData, recordingId, reason: .sessionExpired)
            case .forbidden:
                return enqueue(payload, photoData, recordingId, reason: .forbidden)
            }
        }
        guard let reviewId else {
            return enqueue(payload, photoData, recordingId, reason: .missingId)
        }
        if let photoData, let image = UIImage(data: photoData) {
            do {
                try await deps.workoutPhotos.upload(
                    clientId: payload.clientId, reviewId: reviewId, image: image)
            } catch {
                let name = deps.workoutUploads.stashPhoto(photoData)
                deps.workoutUploads.queuePhoto(
                    clientId: payload.clientId, reviewId: reviewId, photoFile: name)
            }
        }
        clearRecording(recordingId)
        return .saved
    }

    private func enqueue(_ payload: Payload, _ photoData: Data?, _ recordingId: String?,
                         reason: QueueReason) -> SaveOutcome {
        var queued = payload
        if let photoData { queued.photoFile = deps.workoutUploads.stashPhoto(photoData) }
        guard deps.workoutUploads.queue(queued) else { return .notQueued }
        clearRecording(recordingId)
        return .queued(reason)
    }

    private func clearRecording(_ recordingId: String?) {
        deps.workoutPhotos.clearActivePhoto(recordingId: recordingId)
        WorkoutRecorder.clearSnapshot(recordingId: recordingId)
    }

    // MARK: Nachreichen

    /// Reicht eingereihte Trainings nach — jetzt und später im Vordergrund
    /// bzw. wenn das Netz zurückkommt.
    func startPendingUploads(clientId: @escaping @MainActor () -> String?) {
        deps.pendingUploads.clientIdProvider = clientId
        deps.pendingUploads.startMonitoring()
    }

    /// `immediately` beim App-Start; sonst kurz entprellt.
    func retryPendingUploads(immediately: Bool = false) {
        deps.pendingUploads.trigger(delay: immediately ? .zero : .seconds(2))
    }

    // MARK: Foto der laufenden Aufzeichnung

    /// Foto verkleinern und als JPEG kodieren.
    func preparePhoto(_ image: UIImage) -> Data? { deps.workoutPhotos.prepare(image) }
    func saveActivePhoto(_ data: Data, recordingId: String) {
        deps.workoutPhotos.saveActivePhotoData(data, recordingId: recordingId)
    }
    func activePhoto(recordingId: String?) -> Data? {
        deps.workoutPhotos.activePhotoData(recordingId: recordingId)
    }
    func clearActivePhoto(recordingId: String?) {
        deps.workoutPhotos.clearActivePhoto(recordingId: recordingId)
    }

    // MARK: Galerie und Trainingsdetail

    func photos(clientId: String, activity: WorkoutActivity?, reviewId: Int? = nil) async throws -> [WorkoutPhoto] {
        try await deps.workoutPhotos.list(clientId: clientId, activity: activity, reviewId: reviewId)
    }

    func photoImage(clientId: String, photoId: Int) async -> UIImage? {
        await deps.workoutPhotos.image(clientId: clientId, photoId: photoId)
    }

    func deletePhoto(clientId: String, photoId: Int) async throws {
        try await deps.workoutPhotos.delete(clientId: clientId, photoId: photoId)
    }

    /// Foto nachträglich zu einem gespeicherten Training. Ein evtl. noch
    /// wartendes älteres Foto aus der Warteschlange würde dieses neuere sonst
    /// beim nächsten App-Start überschreiben — darum zuerst verwerfen.
    func replacePhoto(clientId: String, reviewId: Int, image: UIImage) async throws {
        deps.workoutUploads.cancelPendingPhoto(reviewId: reviewId)
        try await deps.workoutPhotos.upload(clientId: clientId, reviewId: reviewId, image: image)
    }

    func track(clientId: String, reviewId: String) async throws -> [GeoPoint] {
        try await deps.performance.getTrack(clientId: clientId, reviewId: reviewId)
    }

    // MARK: Sensoren

    /// Im Simulator und im Demo-Modus simulierte Quellen, sonst die echten.
    func makeHeartRateSource(demo: Bool) -> HeartRateSource {
        deps.sensors.makeHeartRateSource(simulated: demo || Self.isSimulator)
    }
    func makeLocationSource(demo: Bool) -> LocationSource {
        deps.sensors.makeLocationSource(simulated: demo || Self.isSimulator)
    }
    /// Für die Sensor-Einstellungen: echte Quellen auch im Simulator.
    func makeSettingsHeartRateSource(demo: Bool) -> HeartRateSource {
        deps.sensors.makeHeartRateSource(simulated: demo)
    }
    func makeSettingsLocationSource(demo: Bool) -> LocationSource {
        deps.sensors.makeLocationSource(simulated: demo)
    }
    var savedStraps: [SavedStrap] { deps.sensors.savedStraps }

    private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    // MARK: Sprachhinweise

    var voiceEnabled: Bool {
        get { deps.voice.isEnabled }
        nonmutating set { deps.voice.isEnabled = newValue }
    }
    func speak(_ text: String) { deps.voice.speak(text) }
    func stopSpeaking() { deps.voice.stop() }
}
