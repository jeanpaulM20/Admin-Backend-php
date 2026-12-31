import CoreLocation
import XCTest
@testable import SihlClient

/// Ortssuche und Einmal-Ortung — mit Attrappen statt MapKit und GPS.
@MainActor
final class LocationModelTests: XCTestCase {

    private final class FakePlaces: PlaceSearchPort {
        var onSuggestions: ((String, [PlaceSuggestion]) -> Void)?
        var onFailure: (() -> Void)?
        private(set) var requested: [String] = []
        private(set) var cancels = 0

        func suggest(query: String, near center: CLLocationCoordinate2D) { requested.append(query) }
        func cancel() { cancels += 1 }
        func resolve(_ suggestion: PlaceSuggestion) async -> FoundPlace? { nil }
        func search(_ query: String, near center: CLLocationCoordinate2D) async -> FoundPlace? { nil }

        func answer(_ query: String, _ titles: [String]) {
            onSuggestions?(query, titles.enumerated().map {
                PlaceSuggestion(id: $0, title: $1, subtitle: "")
            })
        }
    }

    private final class FakeLocation: OneShotLocationPort {
        var permission: LocationPermission = .authorized
        var fix: LocationFix = .failed
        private(set) var calls = 0
        private var waiting: CheckedContinuation<LocationFix, Never>?
        var holdBack = false

        func locate() async -> LocationFix {
            calls += 1
            guard holdBack else { return fix }
            return await withCheckedContinuation { waiting = $0 }
        }
        func release() { waiting?.resume(returning: fix); waiting = nil }
    }

    private let zurich = CLLocationCoordinate2D(latitude: 47.37, longitude: 8.54)

    // MARK: Ortssuche

    func testVorschlaegeZumAktuellenSuchtext() {
        let places = FakePlaces()
        let model = LocationSearchModel(places: places)
        model.update(query: "Thal", near: zurich)
        places.answer("Thal", ["Thalwil", "Thal SG"])
        XCTAssertEqual(model.suggestions.map(\.title), ["Thalwil", "Thal SG"])
        XCTAssertEqual(model.topSuggestion(for: " Thal ")?.title, "Thalwil")
    }

    func testVerspaeteteAntwortWirdVerworfen() {
        let places = FakePlaces()
        let model = LocationSearchModel(places: places)
        model.update(query: "Thal", near: zurich)
        model.update(query: "Thalwil", near: zurich)
        places.answer("Thal", ["Thal SG"])
        XCTAssertTrue(model.suggestions.isEmpty)
    }

    func testObersterVorschlagNurZumSelbenText() {
        let places = FakePlaces()
        let model = LocationSearchModel(places: places)
        model.update(query: "Thal", near: zurich)
        places.answer("Thal", ["Thalwil"])
        XCTAssertNil(model.topSuggestion(for: "Thalheim"))
        XCTAssertNil(model.topSuggestion(for: "  "))
    }

    func testLeererTextRaeumtAuf() {
        let places = FakePlaces()
        let model = LocationSearchModel(places: places)
        model.update(query: "Thal", near: zurich)
        places.answer("Thal", ["Thalwil"])
        model.update(query: "  ", near: zurich)
        XCTAssertTrue(model.suggestions.isEmpty)
        XCTAssertEqual(places.cancels, 1)
        // Antwort nach dem Leeren taucht nicht wieder auf
        places.answer("Thal", ["Thalwil"])
        XCTAssertTrue(model.suggestions.isEmpty)
    }

    func testFehlerLeertDieVorschlaege() {
        let places = FakePlaces()
        let model = LocationSearchModel(places: places)
        model.update(query: "Thal", near: zurich)
        places.answer("Thal", ["Thalwil"])
        places.onFailure?()
        XCTAssertTrue(model.suggestions.isEmpty)
        XCTAssertNil(model.topSuggestion(for: "Thal"))
    }

    // MARK: Treffer

    func testOrtschaftWirdAngehaengt() {
        let place = FoundPlace(coordinate: zurich, name: "Bahnhofstrasse 1", locality: "Kilchberg",
                               radius: 50, fallbackName: "x")
        XCTAssertEqual(place.name, "Bahnhofstrasse 1, Kilchberg")
    }

    func testOrtschaftNichtDoppelt() {
        let place = FoundPlace(coordinate: zurich, name: "Thalwil", locality: "Thalwil",
                               radius: 2000, fallbackName: "x")
        XCTAssertEqual(place.name, "Thalwil")
    }

    func testOhneNameGiltDerSuchtext() {
        let place = FoundPlace(coordinate: zurich, name: nil, locality: nil, radius: nil, fallbackName: "Sihlwald")
        XCTAssertEqual(place.name, "Sihlwald")
    }

    func testAusschnittHatUnterUndObergrenze() {
        func span(_ radius: Double?) -> Double {
            FoundPlace(coordinate: zurich, name: "x", locality: nil, radius: radius, fallbackName: "x").span
        }
        XCTAssertEqual(span(50), 0.008, accuracy: 1e-9)            // Hausnummer: Untergrenze
        XCTAssertEqual(span(2000), 2000 * 2.8 / 111_000, accuracy: 1e-9)
        XCTAssertEqual(span(500_000), 0.8, accuracy: 1e-9)         // Land: Obergrenze
        XCTAssertEqual(span(nil), 0.008, accuracy: 1e-9)           // ohne Angabe: 300 m
    }

    // MARK: Einmal-Ortung

    private func locate(_ locator: OneShotLocator) async -> LocationFix {
        await withCheckedContinuation { c in locator.locate { c.resume(returning: $0) } }
    }

    func testOrtungLiefertDenStandort() async {
        let location = FakeLocation()
        location.fix = .located(zurich)
        let locator = OneShotLocator(location: location)
        guard case .located(let c) = await locate(locator) else { return XCTFail() }
        XCTAssertEqual(c.latitude, zurich.latitude)
        XCTAssertFalse(locator.isLocating)
    }

    func testAbgelehnteBerechtigung() async {
        let location = FakeLocation()
        location.permission = .denied
        location.fix = .denied
        let locator = OneShotLocator(location: location)
        XCTAssertTrue(locator.isDenied)
        XCTAssertFalse(locator.isAuthorized)
        guard case .denied = await locate(locator) else { return XCTFail() }
    }

    func testZweiteAnfrageWaehrendDerOrtungWirdIgnoriert() async {
        let location = FakeLocation()
        location.holdBack = true
        location.fix = .located(zurich)
        let locator = OneShotLocator(location: location)
        var answers = 0
        let done = expectation(description: "Ortung fertig")
        locator.locate { _ in answers += 1; done.fulfill() }
        XCTAssertTrue(locator.isLocating)
        locator.locate { _ in answers += 1 }
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)
        location.release()
        await fulfillment(of: [done], timeout: 2)
        XCTAssertEqual(location.calls, 1)
        XCTAssertEqual(answers, 1)
        XCTAssertFalse(locator.isLocating)
    }
}
