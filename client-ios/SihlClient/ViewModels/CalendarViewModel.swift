import Foundation

// MARK: - Internal slot types

struct CalTimeSlot: Identifiable, Equatable {
    /// Die Startminute ist an einem Tag eindeutig — stabile Identität über
    /// jedes Neuzeichnen hinweg.
    var id: Int { startMin }
    let startMin: Int
    var timeStr:    String { CalTimeSlot.fmt(startMin) }
    var endTimeStr: String { CalTimeSlot.fmt(startMin + 60) }
    /// „06:00–07:00" — Start und Ende in einer Zeile, damit die Endzeit
    /// nicht wie die Startzeit des nächsten Slots gelesen wird.
    var rangeStr:   String { "\(timeStr)–\(endTimeStr)" }

    static func fmt(_ min: Int) -> String {
        String(format: "%02d:%02d", min / 60, min % 60)
    }
}

struct SlotOption {
    let trainerId: String
    let locationId: String?
    let trainingTypeId: String?
}

struct SlotSelection {
    let trainerId: String
    let locationId: String
    let trainingTypeId: String?
}

// MARK: - CalendarViewModel

/// Pendant zu `providers/appointment_provider.dart` (Kalender-Teil) +
/// `providers/preference_provider.dart`.
@MainActor @Observable
final class CalendarViewModel {

    // State
    var isLoading    = false
    var error: String?
    var calendarData: CalendarData? {
        didSet { slotCache.removeAll() }
    }

    /// Berechnete Startzeiten je Tag. Die Monatsansicht fragt bei jedem
    /// Neuzeichnen jeden Tag ab; neu gerechnet wird nur nach frischen Daten
    /// oder wenn der Eintrag älter als eine Minute ist (12-Stunden-Regel
    /// hängt an der Uhrzeit).
    @ObservationIgnored private var slotCache: [String: (at: Date, slots: [CalTimeSlot])] = [:]
    private static let slotCacheLifetime: TimeInterval = 60

    // Preferences
    var prefTrainerId:  String?
    var prefLocationId: String?

    // Action flags
    var isBooking    = false
    var isCancelling = false
    var toast: AppToast?

    // Calendar navigation state
    var selectedDate:  Date = ZurichTime.calendar.startOfDay(for: Date())
    var displayMonth:  Date = {
        let cal = ZurichTime.calendar
        let c = cal.dateComponents([.year, .month], from: Date())
        return cal.date(from: c) ?? Date()
    }()

    private let apptService: any AppointmentPort
    private let prefService: any PreferencePort

    init(appointments: (any AppointmentPort)? = nil, preferences: (any PreferencePort)? = nil) {
        self.apptService = appointments ?? Dependencies.current.appointments
        self.prefService = preferences ?? Dependencies.current.makePreferences()
    }

    // MARK: - Load

    /// Lädt Kalender + Präferenzen. Läuft bereits ein Ladevorgang, wird danach
    /// erneut geladen (z. B. nach Buchen/Absagen), statt den Aufruf zu verwerfen.
    func load(clientId: String) async {
        // Demo/ohne Session: keine Requests ohne Token
        guard !clientId.isEmpty, clientId != "demo" else { return }
        if let running = loadTask {
            reloadRequested = true
            await running.value
            return
        }
        let task = Task { await performLoad(clientId: clientId) }
        loadTask = task
        await task.value
        loadTask = nil
    }

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var reloadRequested = false

    private func performLoad(clientId: String) async {
        isLoading = true
        repeat {
            reloadRequested = false
            error = nil
            async let calTask   = apptService.getCalendarData(clientId: clientId)
            async let prefTask  = prefService.getPreferences(clientId: clientId)

            do { calendarData = try await calTask } catch { self.error = error.localizedDescription }
            // App über Nacht offen: Auswahl nicht auf einem vergangenen Tag lassen
            let today = ZurichTime.calendar.startOfDay(for: Date())
            if selectedDate < today { selectedDate = today }
            if let prefs = try? await prefTask {
                prefTrainerId  = prefs["trainer_id"] ?? nil
                prefLocationId = prefs["location_id"] ?? nil
            }
        } while reloadRequested
        isLoading = false
    }

    // MARK: - Calendar Queries

    func eventsForDay(_ day: Date) -> [Appointment] {
        guard let cal = calendarData else { return [] }
        return cal.appointments
            .filter { ZurichTime.calendar.isDate($0.startDate, inSameDayAs: day) }
            .sorted {
                let ac = $0.status.lowercased() == "cancelled" ? 1 : 0
                let bc = $1.status.lowercased() == "cancelled" ? 1 : 0
                return ac == bc ? $0.startDate < $1.startDate : ac < bc
            }
    }

    func availabilityForDay(_ day: Date) -> [AvailabilityInterval] {
        guard let cal = calendarData else { return [] }
        let dateStr = dayString(day)
        return cal.availabilityIntervals.filter { $0.date == dateStr }
    }

    func slotsForDay(_ day: Date) -> [CalTimeSlot] {
        guard let cal = calendarData else { return [] }
        let key = dayString(day)
        let now = Date()
        if let hit = slotCache[key], now.timeIntervalSince(hit.at) < Self.slotCacheLifetime {
            return hit.slots
        }
        let slots = generateSlots(day: day, calData: cal, now: now)
        slotCache[key] = (now, slots)
        return slots
    }

    func optionsForSlot(_ slot: CalTimeSlot, day: Date) -> [SlotOption] {
        guard let cal = calendarData else { return [] }
        return getOptionsForSlot(slot, day: day, calData: cal)
    }

    /// Grüner Punkt im Monat: gibt es an dem Tag mindestens eine buchbare
    /// Startzeit? Gleiche Prüfung wie die Slot-Liste (12h, Konflikte, Puffer).
    func hasAnyBookableWindow(for day: Date) -> Bool {
        !slotsForDay(day).isEmpty
    }

    // MARK: - Booking

    func book(slot: CalTimeSlot, selection: SlotSelection, clientId: String) async {
        guard !isBooking else { return }
        isBooking = true; toast = nil

        guard let cal = calendarData else { isBooking = false; return }
        // Trainingsart der gewählten Verfügbarkeit; Standard nur als Rückfall
        let typeId = selection.trainingTypeId ?? cal.defaultTypeId ?? ""

        do {
            try await apptService.bookAppointment(
                clientId: clientId,
                trainerId: selection.trainerId,
                trainingTypeId: typeId,
                date: dayString(selectedDate),
                starttime: slot.timeStr,
                locationId: selection.locationId,
                duration: 60
            )
            // Save preferences (silent fail)
            try? await prefService.savePreferences(clientId: clientId, prefs: [
                "trainer_id":      selection.trainerId,
                "training_type_id": typeId,
                "location_id":     selection.locationId,
            ])
            prefTrainerId  = selection.trainerId
            prefLocationId = selection.locationId
            // Refresh calendar
            await load(clientId: clientId)
            toast = AppToast(message: "Termin erfolgreich gebucht!", style: .success)
        } catch {
            toast = AppToast(message: error.localizedDescription, style: .error)
        }
        isBooking = false
    }

    /// Was aus der Lektion eines abgesagten Termins wurde.
    enum CancelOutcome { case refunded, forfeited, noCharge }

    /// Wirft bei Fehler — auch wenn das Backend `success != true` meldet.
    func cancel(appointment: Appointment, clientId: String) async throws -> CancelOutcome {
        isCancelling = true
        defer { isCancelling = false }
        let result = try await apptService.cancelAppointment(
            clientId: clientId, appointmentId: appointment.id
        )
        guard let result else {
            throw APIError(statusCode: -1, message: "Der Termin konnte nicht abgesagt werden.")
        }
        await load(clientId: clientId)
        // Ohne Abbuchung (z. B. vom Trainer eingetragen) gibt es weder
        // Gutschrift noch Verfall. Ältere Backends melden `creditCharged` nicht.
        let charged = result["creditCharged"] as? Bool ?? (appointment.creditsCharged > 0)
        guard charged else { return .noCharge }
        return (result["creditRefunded"] as? Bool ?? false) ? .refunded : .forfeited
    }

    // MARK: - Slot Generation (1:1 aus Flutter portiert)

    func generateSlots(day: Date, calData: CalendarData, now: Date = Date()) -> [CalTimeSlot] {
        let slotDuration = 60
        let slotStep     = 30
        let dateStr      = dayString(day)

        let dayAvail = calData.availabilityIntervals.filter { $0.date == dateStr }
        if dayAvail.isEmpty { return [] }

        // Alle möglichen 30-Min-Startzeiten aus den Verfügbarkeitsfenstern
        var allMinutes = Set<Int>()
        for a in dayAvail {
            guard let fromMin = parseTime(a.from), let toMin = parseTime(a.to) else { continue }
            var m = fromMin
            while m + slotDuration <= toMin { allMinutes.insert(m); m += slotStep }
        }
        if allMinutes.isEmpty { return [] }

        let cal = ZurichTime.calendar
        var slots: [CalTimeSlot] = []

        for startMin in allMinutes.sorted() {
            let endMin = startMin + slotDuration

            // 12h Vorlauf
            guard let slotTime = cal.date(bySettingHour: startMin / 60,
                                          minute: startMin % 60,
                                          second: 0, of: day),
                  slotTime.timeIntervalSince(now) / 3600.0 >= 12 else { continue }

            // Client-Doppelbuchung prüfen
            var clientConflict = false
            for a in calData.appointments {
                guard a.status.lowercased() != "cancelled",
                      cal.isDate(a.startDate, inSameDayAs: day) else { continue }
                let aStart = ZurichTime.minuteOfDay(a.startDate)
                let aEnd   = aStart + a.duration
                if startMin < aEnd && aStart < endMin { clientConflict = true; break }
            }
            if clientConflict { continue }

            // Mind. ein Trainer+Standort frei?
            var anyFree = false
            for a in dayAvail {
                guard let fromMin = parseTime(a.from), let toMin = parseTime(a.to),
                      startMin >= fromMin, endMin <= toMin else { continue }
                if calData.isTrainerFreeForAvailability(trainerId: a.trainerId, locationId: a.locationId,
                                                        dateStr: dateStr, startMin: startMin, endMin: endMin) {
                    anyFree = true; break
                }
            }
            if !anyFree { continue }

            slots.append(CalTimeSlot(startMin: startMin))
        }
        return slots
    }

    private func getOptionsForSlot(_ slot: CalTimeSlot, day: Date, calData: CalendarData) -> [SlotOption] {
        let dateStr  = dayString(day)
        let startMin = slot.startMin
        let endMin   = startMin + 60
        let dayAvail = calData.availabilityIntervals.filter { $0.date == dateStr }

        var options: [SlotOption] = []
        for a in dayAvail {
            guard let fromMin = parseTime(a.from), let toMin = parseTime(a.to),
                  startMin >= fromMin, endMin <= toMin else { continue }
            if calData.isTrainerFreeForAvailability(trainerId: a.trainerId, locationId: a.locationId,
                                                    dateStr: dateStr, startMin: startMin, endMin: endMin) {
                options.append(SlotOption(trainerId: a.trainerId,
                                          locationId: a.locationId,
                                          trainingTypeId: a.trainingTypeId))
            }
        }
        // Deduplizieren nach trainer+location
        var seen = Set<String>()
        return options.filter { o in
            let key = "\(o.trainerId):\(o.locationId ?? "")"
            return seen.insert(key).inserted
        }
    }

    // MARK: - Helpers

    func parseTime(_ time: String) -> Int? {
        CalendarData.minutes(time)
    }

    /// "yyyy-MM-dd" in Zürcher Zeit, gregorianisch (auch an das Backend).
    private func dayString(_ date: Date) -> String {
        ZurichTime.dayString(date)
    }
}
