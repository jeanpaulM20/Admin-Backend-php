import SwiftUI
import MapKit

// MARK: - TourDetailView (T1/T4: Route, Stats, GPX-Export, Tour starten)

/// Zeigt eine Route: aus OSM (per Tour-ID nachgeladen), aus dem
/// Rundtouren-Generator oder aus einer GPX-Datei (bereits geladen).
struct TourDetailView: View {
    @Environment(AuthViewModel.self) private var auth

    let title: String
    private let tourId: String?

    @State private var detail: TourDetail?
    @State private var isLoading: Bool
    @State private var error: String?
    @Environment(RecordingLauncher.self) private var launcher
    @State private var gpxURL: URL?
    @State private var showMapFullscreen = false

    /// OSM-Tour aus der Discovery (Detail wird nachgeladen).
    init(tour: Tour) {
        self.title = tour.name
        self.tourId = tour.id
        _detail = State(initialValue: nil)
        _isLoading = State(initialValue: true)
    }

    /// Bereits geladene Route (Rundtouren-Generator, GPX-Import).
    init(detail: TourDetail) {
        self.title = detail.name
        self.tourId = nil
        _detail = State(initialValue: detail)
        _isLoading = State(initialValue: false)
    }

    private var isDemo: Bool { auth.clientId == "demo" }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            if isLoading {
                LoadingView(message: "Lade Route…")
            } else if let error {
                ErrorStateView(message: error) { load() }
            } else if let detail {
                content(detail)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // GPX-Export (T4) — sobald die Geometrie da ist
            if let url = gpxURL {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: url) {
                        Label("Route als GPX teilen", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                            .font(.subheadline)
                            .foregroundStyle(AppColor.muted)
                    }
                    .accessibilityLabel("Route als GPX teilen")
                }
            }
        }
        .task {
            load()
        }
        .onChange(of: detail?.id) { _, _ in prepareGPX() }
        .fullScreenCover(isPresented: $showMapFullscreen) {
            if let detail {
                TourMapFullscreenView(detail: detail)
            }
        }
    }

    private func content(_ d: TourDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.stack) {

                // Karte mit allen Routen-Segmenten — statisch (sonst
                // kollidieren Karten-Gesten mit dem Seiten-Scrollen);
                // Tap oder Button öffnet die interaktive Vollbild-Ansicht
                Map {
                    ForEach(d.segments.indices, id: \.self) { i in
                        MapPolyline(coordinates: d.segments[i])
                            .stroke(AppColor.track, lineWidth: 3)
                    }
                }
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
                .allowsHitTesting(false)
                .overlay(alignment: .topTrailing) {
                    Button {
                        showMapFullscreen = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.app(15, weight: .semibold))
                            .foregroundStyle(AppColor.muted)
                            .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                            .background(AppColor.surface, in: Circle())
                            .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
                    }
                    .padding(10)
                    .accessibilityLabel("Karte im Vollbild ansehen")
                }
                .contentShape(RoundedRectangle(cornerRadius: AppRadius.card))
                .onTapGesture { showMapFullscreen = true }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Routenkarte")
                .padding(.top, AppSpacing.stack)

                // Kennzahlen
                HStack(spacing: AppSpacing.stack) {
                    if let km = d.distanceKm {
                        stat("Distanz",
                             km < 1 ? "\(Int((km * 1000).rounded()))" : String(format: "%.1f", km),
                             km < 1 ? "m" : "km")
                    }
                    if let min = d.durationMin {
                        stat("Dauer ca.", TourFormat.duration(min), "")
                    }
                    if let gain = d.elevationGain {
                        if let loss = d.elevationLoss {
                            stat("Höhenmeter", "↑\(gain) ↓\(loss)", "m")
                        } else {
                            stat("Höhenmeter", "\(gain)", "m")
                        }
                    } else if let diff = d.difficulty {
                        stat("Schwierigkeit", diff, "")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if d.elevationGain != nil, let diff = d.difficulty {
                    HStack(spacing: 8) {
                        Image(systemName: tourActivityIcon(d.activity))
                            .font(.footnote).foregroundStyle(AppColor.muted)
                        Text("Schwierigkeit: \(diff)")
                            .font(.footnote).foregroundStyle(AppColor.muted)
                    }
                }

                // Höhenprofil — sobald die Quelle Höhen liefert (Planer,
                // Rundtour, GPX mit <ele>)
                if ElevationProfileView.hasProfile(d.elevations) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Höhenprofil")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(AppColor.muted)
                        ElevationProfileView(segments: d.segments, elevations: d.elevations)
                            .frame(height: 140)
                    }
                    .padding(AppSpacing.card)
                    .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
                }

                // Fakten — offizielle Stadt-Zürich-Angaben haben Vorrang vor OSM
                if let belag = d.official?.belag {
                    factRow("road.lanes", "Belag: \(belag)")
                } else if let surface = Self.surfaceLabel(d.surface) {
                    factRow("road.lanes", "Belag: \(surface)")
                }
                if let licht = d.official?.beleuchtung {
                    factRow("lightbulb", "Beleuchtung: \(licht)")
                } else if d.lit == true {
                    // Ohne Schaltzeiten aus OSM kein Zeitversprechen (viele
                    // Anlagen schalten z. B. um 22 Uhr ab)
                    factRow("lightbulb", "Beleuchtet")
                }
                if let km = d.distanceKm, km > 0, km < 1 {
                    factRow("arrow.triangle.2.circlepath",
                            "1 km ≈ \(Self.roundsLabel(1.0 / km)) Runden")
                }
                if let info = d.official?.gelaendeinfo {
                    factRow("ruler", info)
                }
                if let garderobe = d.official?.garderobe {
                    factRow("tshirt", "Garderobe: \(garderobe)")
                }
                if let kontakt = d.official?.kontakt {
                    factRow("phone", kontakt)
                }

                // Herkunft/Netzwerk
                if d.networkLabel != nil || d.operatorName != nil {
                    HStack(spacing: 8) {
                        Image(systemName: "signpost.right")
                            .font(.footnote)
                            .foregroundStyle(AppColor.brass)
                        Text([d.networkLabel, d.operatorName]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(AppColor.muted)
                    }
                }

                if let desc = d.description, !desc.isEmpty {
                    Text(desc)
                        .font(.subheadline)
                        .foregroundStyle(AppColor.text)
                        .padding(AppSpacing.card)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
                }

                // Übergabe an die Aufzeichnung im Start-Tab (Phase 5.1) —
                // `asRoute` trägt die gesetzten Punkte für „nächster Punkt" mit
                Button("Tour starten") { launcher.start(d.asRoute) }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!Self.hasGeometry(d))
                    .opacity(Self.hasGeometry(d) ? 1 : 0.45)
                    .padding(.top, 8)

                Text(Self.footnote(d))
                    .font(.caption)
                    .foregroundStyle(AppColor.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
            .padding(.horizontal, AppSpacing.screen)
            .padding(.bottom, AppSpacing.bottomInset)
            .contentColumn()
        }
    }

    /// Ohne Linie (mind. zwei Punkte) gibt es nichts zu folgen.
    static func hasGeometry(_ d: TourDetail) -> Bool {
        d.segments.contains { $0.count >= 2 }
    }

    /// Hinweis + Quellenangabe; GPX-Importe stammen nicht aus OSM.
    static func footnote(_ d: TourDetail) -> String {
        var parts: [String] = []
        if d.durationMin != nil && d.elevationGain == nil {
            parts.append("Die Dauer ist eine Schätzung ohne Höhenmeter.")
        }
        parts.append(d.isImported ? "Routendaten: importierte GPX-Datei."
                                  : "Routendaten: © OpenStreetMap-Mitwirkende (ODbL).")
        if d.official != nil { parts.append("Anlagen-Infos: Stadt Zürich (Open Data).") }
        return parts.joined(separator: " ")
    }

    private func factRow(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundStyle(AppColor.muted)
            Text(text)
                .font(.footnote)
                .foregroundStyle(AppColor.muted)
        }
    }

    /// Runden pro Kilometer: ganzzahlig, wenn es (fast) aufgeht, sonst eine
    /// Dezimalstelle (400-m-Bahn → "2.5", 330-m-Bahn → "3").
    static func roundsLabel(_ rounds: Double) -> String {
        abs(rounds - rounds.rounded()) < 0.15
            ? "\(Int(rounds.rounded()))"
            : String(format: "%.1f", rounds)
    }

    /// OSM-surface → deutsche Bezeichnung (nur bekannte Werte, sonst nichts).
    static func surfaceLabel(_ surface: String?) -> String? {
        switch surface {
        case "woodchips":            return "Holzschnitzel/Sägemehl (gelenkschonend)"
        case "wood":                 return "Holz"
        case "fine_gravel":          return "Feinkies"
        case "gravel":               return "Kies"
        case "asphalt":              return "Asphalt"
        case "ground", "dirt", "earth": return "Naturweg"
        case "grass":                return "Rasen"
        case "compacted":            return "befestigter Weg"
        default:                     return nil
        }
    }

    private func stat(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 4) {
            // Einheit steht in allen Kacheln neben der Zahl, nie darunter
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.app(15, weight: .black))
                    .foregroundStyle(AppColor.text)
                if !unit.isEmpty {
                    Text(unit).font(.caption).foregroundStyle(AppColor.muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(AppColor.muted)
        }
        .padding(.vertical, AppSpacing.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
        .accessibilityElement(children: .combine)
    }

    private func load() {
        // Bereits geladen (Generator/GPX) → nur GPX-Export vorbereiten
        guard detail == nil else { prepareGPX(); return }
        guard let tourId else { return }
        error = nil
        isLoading = true
        if isDemo {
            detail = TourUseCases().demoDetail(tourId)
            isLoading = false
            prepareGPX()
            return
        }
        guard let clientId = auth.clientId else {
            // Ohne Anmeldung nicht endlos laden
            isLoading = false
            error = "Bitte melde dich an, um die Route zu laden."
            return
        }
        Task {
            do {
                detail = try await TourUseCases().detail(clientId: clientId, tourId: tourId)
                if detail == nil { error = "Route konnte nicht geladen werden." }
            } catch {
                self.error = "Route konnte nicht geladen werden."
            }
            isLoading = false
            prepareGPX()
        }
    }

    private func prepareGPX() {
        guard let d = detail, !d.segments.isEmpty else { return }
        gpxURL = TourUseCases().writeGPX(name: d.name, segments: d.segments, elevations: d.elevations)
    }
}

// MARK: - TourMapFullscreenView

/// Interaktive Vollbild-Karte der Route — zum Erkunden vor dem Start
/// (zoomen, verschieben), mit Start-/Ziel-Markern und Kennzahlen-Pille.
private struct TourMapFullscreenView: View {
    @Environment(\.dismiss) private var dismiss
    let detail: TourDetail

    /// Start und Ziel liegen (fast) aufeinander → Rundtour.
    private var routeEndsMeet: Bool {
        guard let a = detail.segments.first?.first,
              let b = detail.segments.last?.last else { return true }
        return CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)) < 50
    }

    var body: some View {
        ZStack {
            Map {
                ForEach(detail.segments.indices, id: \.self) { i in
                    MapPolyline(coordinates: detail.segments[i])
                        .stroke(AppColor.track, lineWidth: 4)
                }
                if let start = detail.segments.first?.first {
                    Annotation(routeEndsMeet ? "Start/Ziel" : "Start", coordinate: start) { flag }
                }
                if !routeEndsMeet, let end = detail.segments.last?.last {
                    Annotation("Ziel", coordinate: end) { flag }
                }
            }
            .mapStyle(.standard)
            .ignoresSafeArea()

            VStack {
                HStack(alignment: .top) {
                    // Kennzahlen-Pille
                    HStack(spacing: 8) {
                        Text(detail.name)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(AppColor.text)
                            .lineLimit(1)
                        if let km = detail.distanceKm {
                            Text("·").foregroundStyle(AppColor.muted)
                            Text(TourFormat.distance(km))
                                .font(.footnote)
                                .foregroundStyle(AppColor.muted)
                        }
                        if let gain = detail.elevationGain {
                            Text("·").foregroundStyle(AppColor.muted)
                            Text("\(gain) m")
                                .font(.footnote)
                                .foregroundStyle(AppColor.muted)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppColor.surface.opacity(0.95), in: Capsule())
                    .overlay(Capsule().stroke(AppColor.border, lineWidth: 1))

                    Spacer(minLength: 8)

                    Button { dismiss() } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.app(15, weight: .semibold))
                            .foregroundStyle(AppColor.muted)
                            .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                            .background(AppColor.surface, in: Circle())
                            .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
                    }
                    .accessibilityLabel("Vollbild schliessen")
                }
                .padding(.horizontal, AppSpacing.screen)
                .padding(.top, AppSpacing.stack)

                Spacer()
            }
        }
    }

    private var flag: some View {
        Image(systemName: "flag.fill")
            .font(.app(12, weight: .semibold))
            .foregroundStyle(AppColor.white)
            .frame(width: 24, height: 24)
            .background(AppColor.blue, in: Circle())
            .overlay(Circle().stroke(AppColor.white, lineWidth: 1.5))
    }
}
