import UIKit
import XCTest
@testable import SihlClient

/// Training speichern — mit Attrappen statt Netzwerk. Zeigt zugleich, dass
/// sich die Anwendungsschicht ohne echte Dienste prüfen lässt.
@MainActor
final class WorkoutSaveTests: XCTestCase {

    private final class FakeUploads: WorkoutUploadPort {
        var uploadResult: Result<Int?, Error> = .success(1)
        var queueAccepts = true
        private(set) var queued: [WorkoutPayload] = []
        private(set) var queuedPhotos = 0

        func upload(_ payload: WorkoutPayload) async throws -> Int? { try uploadResult.get() }
        func classify(_ error: Error) -> WorkoutUploadFailure { WorkoutUploadService.classify(error) }
        func queue(_ payload: WorkoutPayload) -> Bool {
            if queueAccepts { queued.append(payload) }
            return queueAccepts
        }
        func cancelPendingPhoto(reviewId: Int) {}
        func stashPhoto(_ data: Data) -> String { "foto.jpg" }
        func queuePhoto(clientId: String, reviewId: Int, photoFile: String) { queuedPhotos += 1 }
    }

    private final class FakePhotos: WorkoutPhotoPort {
        var uploadFails = false
        private(set) var uploads = 0
        private(set) var cleared = 0

        func upload(clientId: String, reviewId: Int, image: UIImage) async throws {
            if uploadFails { throw URLError(.timedOut) }
            uploads += 1
        }
        func list(clientId: String, activity: WorkoutActivity?, reviewId: Int?) async throws -> [WorkoutPhoto] { [] }
        func image(clientId: String, photoId: Int) async -> UIImage? { nil }
        func delete(clientId: String, photoId: Int) async throws {}
        func saveActivePhotoData(_ data: Data, recordingId: String) {}
        func activePhotoData(recordingId: String?) -> Data? { nil }
        func clearActivePhoto(recordingId: String?) { cleared += 1 }
        func prepare(_ image: UIImage) -> Data? { nil }
    }

    private let uploads = FakeUploads()
    private let photos = FakePhotos()

    private var workouts: WorkoutUseCases {
        var deps = Dependencies.live
        deps.workoutUploads = uploads
        deps.workoutPhotos = photos
        return WorkoutUseCases(deps: deps)
    }

    private let payload = WorkoutPayload(
        clientId: "7", trainingType: "Joggen", startedAt: Date(timeIntervalSince1970: 0),
        duration: "00:10:00", samples: [])

    private var photoData: Data {
        UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2))
            .image { $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2)) }
            .jpegData(compressionQuality: 0.8)!
    }

    func testGespeichertRaeumtDieAufzeichnungAuf() async {
        let outcome = await workouts.save(payload, photoData: nil, recordingId: nil)
        guard case .saved = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(photos.cleared, 1)
        XCTAssertTrue(uploads.queued.isEmpty)
    }

    func testFotoWirdHochgeladen() async {
        _ = await workouts.save(payload, photoData: photoData, recordingId: nil)
        XCTAssertEqual(photos.uploads, 1)
        XCTAssertEqual(uploads.queuedPhotos, 0)
    }

    func testFotoWirdEingereihtWennSeinUploadScheitert() async {
        photos.uploadFails = true
        let outcome = await workouts.save(payload, photoData: photoData, recordingId: nil)
        guard case .saved = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(uploads.queuedPhotos, 1)
    }

    func testOhneNetzWirdSamtFotoEingereiht() async {
        uploads.uploadResult = .failure(URLError(.notConnectedToInternet))
        let outcome = await workouts.save(payload, photoData: photoData, recordingId: nil)
        guard case .queued(.noNetwork) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(uploads.queued.first?.photoFile, "foto.jpg")
        XCTAssertEqual(photos.cleared, 1)
    }

    func testServerfehlerWirdEingereiht() async {
        uploads.uploadResult = .failure(APIError(statusCode: 503, message: "x"))
        let outcome = await workouts.save(payload, photoData: nil, recordingId: nil)
        guard case .queued(.serverUnreachable) = outcome else { return XCTFail("\(outcome)") }
    }

    func testAbgelaufeneSitzungWirdEingereiht() async {
        uploads.uploadResult = .failure(APIError(statusCode: 401, message: "x"))
        let outcome = await workouts.save(payload, photoData: nil, recordingId: nil)
        guard case .queued(.sessionExpired) = outcome else { return XCTFail("\(outcome)") }
    }

    func testAblehnungBleibtLiegen() async {
        uploads.uploadResult = .failure(APIError(statusCode: 400, message: "Dauer fehlt"))
        let outcome = await workouts.save(payload, photoData: nil, recordingId: nil)
        guard case .rejected = outcome else { return XCTFail("\(outcome)") }
        XCTAssertTrue(uploads.queued.isEmpty)
        XCTAssertEqual(photos.cleared, 0, "Abgelehnt: Aufzeichnung und Foto bleiben")
    }

    func testOhneIdWirdEingereiht() async {
        uploads.uploadResult = .success(nil)
        let outcome = await workouts.save(payload, photoData: nil, recordingId: nil)
        guard case .queued(.missingId) = outcome else { return XCTFail("\(outcome)") }
    }

    func testNichtEingereihtBleibtLiegen() async {
        uploads.uploadResult = .failure(URLError(.timedOut))
        uploads.queueAccepts = false
        let outcome = await workouts.save(payload, photoData: nil, recordingId: nil)
        guard case .notQueued = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(photos.cleared, 0)
    }
}
