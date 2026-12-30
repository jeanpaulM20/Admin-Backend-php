import XCTest
@testable import SihlClient

/// Startzeiten-Regeln des Kalenders — dieselben Regeln prüft das Backend in
/// `nestjs-backend/src/client/booking/__tests__/booking-rules.spec.ts`.
@MainActor
final class CalendarSlotTests: XCTestCase {

    private let dayStr = "2027-01-11"   // Montag, Winterzeit
    private var day: Date { ZurichTime.apiDay.date(from: dayStr)! }
    /// Weit vor dem Tag: die 12-Stunden-Regel greift nicht.
    private var early: Date { ZurichTime.apiDayTime.date(from: "2027-01-01 08:00")! }

    private func data(availability: [[String: Any]],
                      appointments: [[String: Any]] = [],
                      trainerBookings: [[String: Any]] = []) -> CalendarData {
        CalendarData(json: [
            "credits": 3,
            "trainers": [["id": 1, "firstname": "A", "lastname": "B"]],
            "training_types": [["id": 1, "name": "Personal Training"]],
            "appointments": appointments,
            "availability": availability,
            "trainer_bookings": trainerBookings,
            "locations": [
                ["id": 1, "name": "Sihl", "buffer_minutes": 30],
                ["id": 2, "name": "See",  "buffer_minutes": 60],
            ],
        ])
    }

    private func window(_ from: String, _ to: String, location: Any = 1) -> [String: Any] {
        ["id": 1, "trainer_id": 1, "date": dayStr, "from": from, "to": to,
         "training_type_id": 1, "location_id": location]
    }

    private func booking(_ start: String, location: Any = 1, status: String = "booked",
                         duration: Int = 60) -> [String: Any] {
        ["id": 9, "trainer_id": 1, "date": dayStr, "starttime": start,
         "duration": duration, "location_id": location, "status": status]
    }

    private func starts(_ cal: CalendarData, now: Date? = nil) -> [String] {
        CalendarViewModel().generateSlots(day: day, calData: cal, now: now ?? early).map(\.timeStr)
    }

    // MARK: - Fenster

    func testFensterWirdIn60MinTermineIm30MinTaktZerlegt() {
        let cal = data(availability: [window("08:00:00", "12:00:00")])
        XCTAssertEqual(starts(cal), ["08:00", "08:30", "09:00", "09:30", "10:00", "10:30", "11:00"])
    }

    func testOhneVerfuegbarkeitKeineStartzeiten() {
        XCTAssertEqual(starts(data(availability: [])), [])
    }

    func testFensterKuerzerAls60MinutenErgibtNichts() {
        XCTAssertEqual(starts(data(availability: [window("08:00:00", "08:45:00")])), [])
    }

    // MARK: - 12 Stunden Vorlauf

    func testNurStartzeitenMitMindestens12StundenVorlauf() {
        let cal = data(availability: [window("08:00:00", "14:00:00")])
        let midnight = ZurichTime.apiDayTime.date(from: "\(dayStr) 00:00")!
        XCTAssertEqual(starts(cal, now: midnight), ["12:00", "12:30", "13:00"])
        let justAfter = midnight.addingTimeInterval(60)
        XCTAssertEqual(starts(cal, now: justAfter), ["12:30", "13:00"])
    }

    // MARK: - Eigene Termine

    func testEigenerTerminSperrtUeberlappendeStartzeiten() {
        let own: [String: Any] = ["id": 5, "date": dayStr, "starttime": "09:00:00",
                                  "duration": 60, "status": "booked", "trainer_id": 2]
        let cal = data(availability: [window("08:00:00", "12:00:00")], appointments: [own])
        XCTAssertEqual(starts(cal), ["08:00", "10:00", "10:30", "11:00"])
    }

    func testAbgesagterEigenerTerminSperrtNicht() {
        let own: [String: Any] = ["id": 5, "date": dayStr, "starttime": "09:00:00",
                                  "duration": 60, "status": "cancelled", "trainer_id": 2]
        let cal = data(availability: [window("08:00:00", "10:00:00")], appointments: [own])
        XCTAssertEqual(starts(cal), ["08:00", "08:30", "09:00"])
    }

    // MARK: - Trainer-Termine und Puffer

    func testGleicherStandortOhnePuffer() {
        let cal = data(availability: [window("08:00:00", "12:00:00")],
                       trainerBookings: [booking("09:00:00", location: 1)])
        XCTAssertEqual(starts(cal), ["08:00", "10:00", "10:30", "11:00"])
    }

    func testAndererStandortMitGroesseremPuffer() {
        // Termin am Standort 2 (60 Min. Puffer), Verfügbarkeit am Standort 1
        let cal = data(availability: [window("07:00:00", "13:00:00")],
                       trainerBookings: [booking("09:00:00", location: 2)])
        XCTAssertEqual(starts(cal), ["07:00", "11:00", "11:30", "12:00"])
    }

    func testFremdkalenderSperrtOhnePuffer() {
        let ext = booking("09:00", location: NSNull(), status: "external")
        let cal = data(availability: [window("08:00:00", "12:00:00")], trainerBookings: [ext])
        XCTAssertEqual(starts(cal), ["08:00", "10:00", "10:30", "11:00"])
    }

    func testAbgesagterTrainerTerminSperrtNicht() {
        let cal = data(availability: [window("08:00:00", "10:00:00")],
                       trainerBookings: [booking("09:00:00", status: "cancelled")])
        XCTAssertEqual(starts(cal), ["08:00", "08:30", "09:00"])
    }

    // MARK: - Verfügbarkeit ohne Standort

    func testOhneStandortZaehltDerGuenstigsteStandort() {
        // Direkt nach dem Termin am Standort 1 ist dort ohne Puffer buchbar
        let cal = data(availability: [window("08:00:00", "12:00:00", location: NSNull())],
                       trainerBookings: [booking("09:00:00", location: 1)])
        XCTAssertEqual(starts(cal), ["08:00", "10:00", "10:30", "11:00"])
    }

    // MARK: - Identität

    func testStartzeitHatStabileIdentitaet() {
        XCTAssertEqual(CalTimeSlot(startMin: 600).id, CalTimeSlot(startMin: 600).id)
        XCTAssertEqual(CalTimeSlot(startMin: 600).rangeStr, "10:00–11:00")
    }
}
