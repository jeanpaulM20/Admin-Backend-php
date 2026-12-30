import SwiftUI

/// Pendant zu `screens/calendar_screen.dart`.
/// Enthält: Monats-Kalender (nativ SwiftUI), Slot-Grid, Termin-Karten.
struct CalendarView: View {
    @Environment(AuthViewModel.self)     private var auth
    @Environment(CalendarViewModel.self) private var vm
    @Environment(\.scenePhase) private var scenePhase

    @State private var bookingSlot: CalTimeSlot?
    @State private var detailAppointment: Appointment?
    @State private var pendingCancelAppt: Appointment?
    /// Absage aus dem Detail-Sheet angefordert — Dialog erst nach dessen Schliessen
    @State private var cancelAfterDismiss: Appointment?
    @State private var showCancelAlert = false
    @State private var showNoCreditsAlert = false

    var body: some View {
        @Bindable var vm = vm
        ZStack {
            AppColor.background.ignoresSafeArea()

            if auth.clientId == "demo" {
                DemoUnavailableView(message: "Der Kalender zeigt deine gebuchten Termine.")
            } else if vm.isLoading && vm.calendarData == nil {
                LoadingView(message: "Lade Kalender…")
            } else if let err = vm.error, vm.calendarData == nil {
                ErrorStateView(message: err) {
                    guard let id = realClientId else { return }
                    Task { await vm.load(clientId: id) }
                }
            } else {
                mainContent
            }
        }
        .task {
            // Bei jedem Öffnen frisch laden (auch zurück aus dem Profil, z. B.
            // nach einem Paketkauf) — vorhandene Daten bleiben sichtbar.
            // Demo/ohne Session: keine Requests ohne Token
            guard let id = realClientId else { return }
            await vm.load(clientId: id)
        }
        .onChange(of: scenePhase) { _, phase in
            // Zurück in der App: Änderungen des Trainers übernehmen
            guard phase == .active, let id = realClientId else { return }
            Task { await vm.load(clientId: id) }
        }
        .refreshable {
            if let id = realClientId { await vm.load(clientId: id) }
        }
        // Booking sheet
        .sheet(item: $bookingSlot) { slot in
            if let cal = vm.calendarData {
                let options = vm.optionsForSlot(slot, day: vm.selectedDate)
                BookingSheet(
                    slot: slot, day: vm.selectedDate,
                    calData: cal, options: options,
                    prefTrainerId: vm.prefTrainerId,
                    prefLocationId: vm.prefLocationId
                ) { selection in
                    Task {
                        guard let id = auth.clientId else { return }
                        await vm.book(slot: slot, selection: selection, clientId: id)
                    }
                }
            }
        }
        // Appointment detail sheet
        .sheet(item: $detailAppointment, onDismiss: {
            // Alert erst nach dem Schliessen zeigen — sonst kollidiert die Präsentation
            if let appt = cancelAfterDismiss {
                cancelAfterDismiss = nil
                pendingCancelAppt  = appt
                showCancelAlert    = true
            }
        }) { appt in
            AppointmentDetailSheet(appointment: appt) {
                cancelAfterDismiss = appt
            }
        }
        // Cancel alert
        .alert("Termin absagen", isPresented: $showCancelAlert, presenting: pendingCancelAppt) { appt in
            Button("Nein", role: .cancel) {}
            Button("Ja, absagen", role: .destructive) {
                Task {
                    guard let id = auth.clientId else { return }
                    do {
                        switch try await vm.cancel(appointment: appt, clientId: id) {
                        case .refunded:
                            vm.toast = AppToast(message: "Termin abgesagt – die Lektion ist wieder in deinem Guthaben.", style: .success)
                        case .forfeited:
                            vm.toast = AppToast(message: "Termin abgesagt – die Lektion verfällt.", style: .neutral)
                        case .noCharge:
                            vm.toast = AppToast(message: "Termin abgesagt.", style: .success)
                        }
                    } catch {
                        vm.toast = AppToast(message: "Absage fehlgeschlagen: \(error.localizedDescription)", style: .error)
                    }
                }
            }
        } message: { appt in
            let hoursUntil = appt.startDate.timeIntervalSinceNow / 3600.0
            if appt.creditsCharged <= 0 {
                Text("Für diesen Termin wurde keine Lektion abgebucht.")
            } else if hoursUntil < 12 {
                Text("Späte Absage (weniger als 12 Stunden vorher): Die Lektion verfällt.")
            } else {
                Text("Die Lektion kommt wieder in dein Guthaben.")
            }
        }
        // No credits alert
        .alert("Kein Guthaben für Lektionen", isPresented: $showNoCreditsAlert) {
            Button("Schliessen", role: .cancel) {}
        } message: {
            Text("Für eine Buchung brauchst du Guthaben für Trainingslektionen. Pakete findest du im Profil unter „Lektionen & Guthaben“.")
        }
        // Toast overlay
        .appToast($vm.toast)
        // Booking loading overlay
        .overlay {
            if vm.isBooking || vm.isCancelling {
                ZStack {
                    AppColor.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(AppColor.primary).scaleEffect(1.4)
                        Text(vm.isBooking ? "Termin wird gebucht…" : "Termin wird abgesagt…")
                            .font(.app(15))
                            .foregroundStyle(AppColor.text)
                    }
                    .padding(AppSpacing.card)
                    .background(AppColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
                }
            }
        }
    }

    /// Client-ID einer echten Session (nicht Demo, nicht leer).
    private var realClientId: String? {
        guard let id = auth.clientId, !id.isEmpty, id != "demo" else { return nil }
        return id
    }

    // MARK: - Main Content

    private var mainContent: some View {
        ScrollView {
            VStack(spacing: 0) {
                // ── Aktualisierung fehlgeschlagen: alter Stand bleibt sichtbar ──
                if vm.error != nil {
                    staleBanner
                        .padding(.horizontal, AppSpacing.screen)
                        .padding(.top, 12)
                }

                // ── Monats-Kalender ────────────────────────────────────────────
                MonthCalendarView(
                    displayMonth: Binding(
                        get: { vm.displayMonth },
                        set: { vm.displayMonth = $0 }
                    ),
                    selectedDate: Binding(
                        get: { vm.selectedDate },
                        set: { vm.selectedDate = $0 }
                    ),
                    calendarData: vm.calendarData,
                    eventsForDay: { vm.eventsForDay($0) },
                    availForDay:  { vm.availabilityForDay($0) },
                    hasBookable:  { vm.hasAnyBookableWindow(for: $0) }
                )
                .padding(.horizontal, AppSpacing.screen)
                .padding(.top, 16)

                // ── Tag-Header ─────────────────────────────────────────────────
                dayHeader.padding(.horizontal, AppSpacing.screen).padding(.top, 10)

                // ── Vorhandene Termine ────────────────────────────────────────
                let events = vm.eventsForDay(vm.selectedDate)
                if !events.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(events) { appt in
                            CalEventCard(appointment: appt) {
                                detailAppointment = appt
                            }
                            .opacity(appt.status.lowercased() == "cancelled" ? 0.45 : 1.0)
                        }
                    }
                    .padding(.horizontal, AppSpacing.screen)
                    .padding(.top, 8)
                }

                // ── Slot-Grid ─────────────────────────────────────────────────
                let slots = vm.slotsForDay(vm.selectedDate)
                let avail = vm.availabilityForDay(vm.selectedDate)

                if !slots.isEmpty {
                    SlotGridView(slots: slots) { slot in
                        Task { await openBooking(slot) }
                    }
                    .padding(.horizontal, AppSpacing.screen)
                    .padding(.top, 8)

                    advanceHint.padding(.bottom, 80)

                } else if avail.isEmpty {
                    EmptyStateView(icon: "calendar.badge.exclamationmark",
                                   message: "Keine Verfügbarkeit an diesem Tag.")
                        .padding(.bottom, 80)
                } else {
                    EmptyStateView(icon: "calendar.badge.exclamationmark",
                                   message: "Keine buchbaren Termine an diesem Tag. Bitte einen anderen Tag wählen.")
                    advanceHint.padding(.bottom, 80)
                }
            }
            .contentColumn()
        }
    }

    /// Slot antippen: Guthaben prüfen (bei 0 erst frisch laden — evtl. gerade
    /// ein Paket gekauft), dann das Buchungs-Sheet öffnen.
    private func openBooking(_ slot: CalTimeSlot) async {
        guard let id = realClientId else { return }
        if (vm.calendarData?.credits ?? 0) <= 0 { await vm.load(clientId: id) }
        guard let cal = vm.calendarData else { return }
        if cal.credits <= 0 { showNoCreditsAlert = true; return }
        if vm.optionsForSlot(slot, day: vm.selectedDate).isEmpty {
            vm.toast = AppToast(message: "Diese Startzeit ist nicht mehr frei.", style: .error)
            return
        }
        bookingSlot = slot
    }

    /// Neuladen schlug fehl, es sind aber noch ältere Daten da: sagen, dass der
    /// Stand veraltet sein kann, und erneutes Laden anbieten.
    private var staleBanner: some View {
        Button {
            guard let id = realClientId else { return }
            Task { await vm.load(clientId: id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.app(15))
                    .foregroundStyle(AppColor.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kalender konnte nicht aktualisiert werden")
                        .font(.app(13, weight: .semibold))
                        .foregroundStyle(AppColor.text)
                    Text("Der Stand ist möglicherweise veraltet. Antippen, um erneut zu laden.")
                        .font(.app(12))
                        .foregroundStyle(AppColor.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if vm.isLoading { ProgressView().tint(AppColor.orange) }
            }
            .padding(AppSpacing.card)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(AppColor.orange.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.card)
                .stroke(AppColor.orange.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(vm.isLoading)
    }

    /// Warum frühe Startzeiten fehlen können.
    private var advanceHint: some View {
        Label("Buchen und kostenlos absagen bis 12 Stunden vor Beginn.", systemImage: "info.circle")
            .font(.app(12))
            .foregroundStyle(AppColor.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AppSpacing.screen)
            .padding(.top, 10)
    }

    // MARK: - Day Header

    private static let dayHeaderFmt = ZurichTime.displayFormatter("EEEE, d. MMMM")

    private var dayHeader: some View {
        let slots = vm.slotsForDay(vm.selectedDate)

        return HStack {
            Text(Self.dayHeaderFmt.string(from: vm.selectedDate))
                .font(.app(15, weight: .semibold))
                .foregroundStyle(AppColor.text)
            Spacer()
            if !slots.isEmpty {
                HStack(spacing: 4) {
                    Circle().fill(AppColor.green).frame(width: 6, height: 6)
                    Text(slots.count == 1 ? "1 Startzeit" : "\(slots.count) Startzeiten")
                        .font(.app(12, weight: .medium))
                        .foregroundStyle(AppColor.green)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(AppColor.green.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.control))
            }
        }
    }

}

// MARK: - Month Calendar View

private struct MonthCalendarView: View {
    @Binding var displayMonth: Date
    @Binding var selectedDate: Date
    let calendarData: CalendarData?
    let eventsForDay: (Date) -> [Appointment]
    let availForDay:  (Date) -> [AvailabilityInterval]
    let hasBookable:  (Date) -> Bool

    private let cal = ZurichTime.calendar
    private let weekDays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    private let columns  = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    private static let monthFmt = ZurichTime.displayFormatter("MMMM yyyy")

    private var monthTitle: String {
        Self.monthFmt.string(from: displayMonth)
    }

    private func monthStart(_ date: Date) -> Date {
        cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
    }

    /// Blättern nur so weit, wie es wählbare Tage gibt.
    private var canGoBack: Bool {
        guard let min = calendarData?.minimumDate else { return true }
        return monthStart(displayMonth) > monthStart(min)
    }
    private var canGoForward: Bool {
        guard let max = calendarData?.maximumDate else { return true }
        return monthStart(displayMonth) < monthStart(max)
    }

    private var showsToday: Bool {
        let today = Date()
        return !cal.isDate(displayMonth, equalTo: today, toGranularity: .month)
            || !cal.isDate(selectedDate, inSameDayAs: today)
    }

    /// Monat wechseln und die Auswahl mitnehmen: heute, wenn der Monat ihn
    /// enthält, sonst der erste wählbare Tag — damit Tag-Überschrift und
    /// Startzeiten nie zu einem Tag gehören, der gar nicht zu sehen ist.
    private func showMonth(_ target: Date) {
        let start = monthStart(target)
        displayMonth = start
        guard !cal.isDate(selectedDate, equalTo: start, toGranularity: .month) else { return }
        let today = cal.startOfDay(for: Date())
        if cal.isDate(today, equalTo: start, toGranularity: .month) {
            selectedDate = today
            return
        }
        var day = start
        if let min = calendarData?.minimumDate, day < min { day = min }
        if let max = calendarData?.maximumDate, day > max { day = max }
        if cal.isDate(day, equalTo: start, toGranularity: .month) { selectedDate = day }
    }

    private func chevron(_ name: String, enabled: Bool) -> some View {
        Image(systemName: name)
            .foregroundStyle(AppColor.muted.opacity(enabled ? 1 : 0.3))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private var monthDays: [Date?] {
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: displayMonth)),
              let range = cal.range(of: .day, in: .month, for: start) else { return [] }
        let offset = (cal.component(.weekday, from: start) + 5) % 7  // Mon=0
        var days: [Date?] = Array(repeating: nil, count: offset)
        for day in range {
            days.append(cal.date(byAdding: .day, value: day - 1, to: start))
        }
        while days.count % 7 != 0 { days.append(nil) }
        return days
    }

    var body: some View {
        VStack(spacing: 0) {
            // Month header
            ZStack {
                Text(monthTitle)
                    .font(.app(15, weight: .bold))
                    .foregroundStyle(AppColor.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    // Platz für Pfeil und „Heute" rechts (links gespiegelt, damit
                    // der Titel mittig bleibt)
                    .padding(.horizontal, 100)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 0) {
                    Button {
                        showMonth(cal.date(byAdding: .month, value: -1, to: displayMonth) ?? displayMonth)
                    } label: {
                        chevron("chevron.left", enabled: canGoBack)
                    }
                    .disabled(!canGoBack)
                    .accessibilityLabel("Voriger Monat")
                    Spacer()
                    if showsToday {
                        Button("Heute") { showMonth(Date()) ; selectedDate = cal.startOfDay(for: Date()) }
                            .font(.app(13, weight: .semibold))
                            .foregroundStyle(AppColor.primary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .accessibilityLabel("Zu heute springen")
                    }
                    Button {
                        showMonth(cal.date(byAdding: .month, value: 1, to: displayMonth) ?? displayMonth)
                    } label: {
                        chevron("chevron.right", enabled: canGoForward)
                    }
                    .disabled(!canGoForward)
                    .accessibilityLabel("Nächster Monat")
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)

            // Week day headers
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(weekDays, id: \.self) { d in
                    Text(d)
                        .font(.app(12))
                        .foregroundStyle(AppColor.muted)
                        .frame(height: 28)
                }
            }

            // Day cells
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(0..<monthDays.count, id: \.self) { i in
                    if let date = monthDays[i] {
                        let events = eventsForDay(date)
                        let avail  = availForDay(date)
                        DayCell(
                            date: date,
                            isSelected: cal.isDate(date, inSameDayAs: selectedDate),
                            isToday:    cal.isDateInToday(date),
                            appointments: events,
                            hasBookable: avail.isEmpty ? false : hasBookable(date),
                            minDate: calendarData?.minimumDate,
                            maxDate: calendarData?.maximumDate
                        ) { selectedDate = date }
                    } else {
                        Color.clear.frame(height: 52)
                    }
                }
            }
            .padding(.bottom, 8)
        }
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.card).stroke(AppColor.border, lineWidth: 1))
    }
}

// MARK: - Day Cell

private struct DayCell: View {
    let date: Date
    let isSelected: Bool
    let isToday: Bool
    let appointments: [Appointment]
    let hasBookable: Bool
    let minDate: Date?
    let maxDate: Date?
    let onTap: () -> Void

    private var isOutOfRange: Bool {
        if let min = minDate, date < min { return true }
        if let max = maxDate, date > max { return true }
        return false
    }

    private var dayNum: Int { ZurichTime.calendar.component(.day, from: date) }

    private static let a11yDateFmt = ZurichTime.displayFormatter("EEEE, d. MMMM")

    /// VoiceOver: Datum + Status statt nur der Tageszahl.
    private var accessibilityText: String {
        var parts = [Self.a11yDateFmt.string(from: date)]
        if isToday { parts.append("heute") }
        if bookedCount == 1 { parts.append("1 Termin gebucht") }
        if bookedCount > 1  { parts.append("\(bookedCount) Termine gebucht") }
        if missedCount > 0  { parts.append(missedCount == 1 ? "1 Termin verpasst" : "\(missedCount) Termine verpasst") }
        if cancelledCount > 0 { parts.append(cancelledCount == 1 ? "1 Termin abgesagt" : "\(cancelledCount) Termine abgesagt") }
        if hasBookable { parts.append("freie Termine verfügbar") }
        if isOutOfRange { parts.append("nicht wählbar") }
        return parts.joined(separator: ", ")
    }

    private var bookedCount:    Int { appointments.filter { $0.status.lowercased() == "booked" || $0.status.lowercased() == "attended" }.count }
    private var missedCount:    Int { appointments.filter { $0.status.lowercased() == "missed"    }.count }
    private var cancelledCount: Int { appointments.filter { $0.status.lowercased() == "cancelled" }.count }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                ZStack {
                    if isSelected {
                        Circle().fill(AppColor.primary).frame(width: 32, height: 32)
                    } else if isToday {
                        Circle().fill(AppColor.primary.opacity(0.3)).frame(width: 32, height: 32)
                    }
                    Text("\(dayNum)")
                        .font(.app(15, weight: isSelected ? .bold : .regular))
                        .foregroundStyle(
                            isOutOfRange ? AppColor.muted.opacity(0.35)
                            : isSelected ? AppColor.white
                            : AppColor.text
                        )
                }
                .frame(width: 36, height: 36)

                // Dot markers
                HStack(spacing: 2) {
                    if hasBookable   { dot(AppColor.green) }
                    if bookedCount > 1 {
                        countDot(AppColor.primary, bookedCount)
                    } else if bookedCount == 1 {
                        dot(AppColor.primary)
                    }
                    if missedCount    > 0 { dot(AppColor.orange) }
                    if cancelledCount > 0 { dot(AppColor.red)    }
                }
                .frame(height: 8)
            }
            .frame(height: 52)
        }
        .buttonStyle(.plain)
        .disabled(isOutOfRange)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }

    private func countDot(_ color: Color, _ n: Int) -> some View {
        Text("\(n)")
            .font(.app(7, weight: .bold))
            .foregroundStyle(AppColor.white)
            .padding(.horizontal, 4)
            .frame(height: 10)
            .background(color)
            .clipShape(Capsule())
    }
}

// MARK: - Slot Grid

private struct SlotGridView: View {
    let slots: [CalTimeSlot]
    let onTap: (CalTimeSlot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2").font(.app(12)).foregroundStyle(AppColor.muted)
                Text("Freie Startzeiten").font(.app(12, weight: .semibold)).foregroundStyle(AppColor.muted)
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 4)

            // Wrap-Layout für Slot-Chips
            FlowLayout(spacing: 6) {
                ForEach(slots) { slot in
                    SlotChip(slot: slot) { onTap(slot) }
                }
            }
            .padding(.horizontal, 10).padding(.bottom, 10)

            // Legende
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(AppColor.green).frame(width: 8, height: 8)
                Text("Antippen zum Buchen").font(.app(10)).foregroundStyle(AppColor.green)
            }
            .padding(.horizontal, 14).padding(.bottom, 10)
        }
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.card).stroke(AppColor.border, lineWidth: 1))
    }
}

private struct SlotChip: View {
    let slot: CalTimeSlot
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            // Mindestbreite für ein ruhiges Raster; bei grosser Schrift wächst
            // die Kachel mit, statt den Text zu stauchen
            Text(slot.rangeStr)
                .font(.app(13, weight: .semibold))
                .foregroundStyle(AppColor.green)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minWidth: 106, minHeight: 44)
            .background(AppColor.green.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.control))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                .stroke(AppColor.green.opacity(0.24), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(slot.timeStr) bis \(slot.endTimeStr) Uhr")
        .accessibilityHint("Termin buchen")
    }
}

// MARK: - Calendar Event Card

struct CalEventCard: View {
    let appointment: Appointment
    let onTap: () -> Void

    private static let timeFmt = ZurichTime.time

    var body: some View {
        let statusLower = appointment.status.lowercased()
        let isCancelled = statusLower == "cancelled"
        let isMissed    = statusLower == "missed"
        // Abgesagt: neutraler Akzent — Zustand signalisieren nur Badge + Opacity.
        let accent: Color = {
            switch statusLower {
            case "cancelled": return AppColor.muted
            case "attended":  return AppColor.green
            case "missed":    return AppColor.orange
            default:          return AppColor.primary
            }
        }()
        let endTime = appointment.startDate.addingTimeInterval(TimeInterval(appointment.duration * 60))

        // Punktgetrennte Meta-Zeile (Muster wie StartView-Terminkarte)
        var metaParts: [String] = [
            "\(Self.timeFmt.string(from: appointment.startDate))–\(Self.timeFmt.string(from: endTime))",
            "\(appointment.duration) Min.",
        ]
        if !appointment.trainerName.isEmpty  { metaParts.append(appointment.trainerName) }
        if !appointment.locationName.isEmpty { metaParts.append(appointment.locationName) }

        return Button(action: onTap) {
            HStack(spacing: 0) {
                // Accent bar
                RoundedRectangle(cornerRadius: 2)
                    .fill(accent)
                    .frame(width: 4, height: 44)
                    .padding(.trailing, 12)

                VStack(alignment: .leading, spacing: 4) {
                    Text(appointment.trainingTypeName.isEmpty ? "Training" : appointment.trainingTypeName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppColor.text)

                    Text(metaParts.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(AppColor.muted)
                        .lineLimit(1)

                    if let plan = appointment.trainingPlanName, !plan.isEmpty {
                        Text(plan)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                            .lineLimit(1)
                    }
                }

                Spacer()

                // Status badge / chevron
                if isCancelled {
                    Text("Abgesagt").font(.app(12)).foregroundStyle(AppColor.red)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(AppColor.red.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: AppRadius.control))
                } else if isMissed {
                    Text("Verpasst").font(.app(12)).foregroundStyle(AppColor.orange)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(AppColor.orange.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: AppRadius.control))
                } else {
                    Image(systemName: "chevron.right").font(.app(15)).foregroundStyle(AppColor.muted)
                }
            }
            .padding(AppSpacing.card)
            .background(accent.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.card).stroke(accent.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Flow Layout (kein LazyVGrid, da variable Breiten)

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        layout(subviews: subviews, in: proposal.replacingUnspecifiedDimensions()).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(subviews: subviews, in: bounds.size)
        for (view, frame) in zip(subviews, result.frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func layout(subviews: Subviews, in size: CGSize) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0; var y: CGFloat = 0; var rowH: CGFloat = 0
        for view in subviews {
            let s = view.sizeThatFits(.unspecified)
            if x + s.width > size.width && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return (CGSize(width: size.width, height: y + rowH), frames)
    }
}
