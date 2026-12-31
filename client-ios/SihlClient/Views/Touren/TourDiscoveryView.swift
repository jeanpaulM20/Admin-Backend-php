import SwiftUI
import MapKit
import UniformTypeIdentifiers

// MARK: - TourDiscoveryView (T1: markierte OSM-Routen entdecken)

/// Komoot-inspirierte Touren-Suche: Karte + Orts-Suche + Aktivität/Radius,
/// Tour-Karten unten. Datenquelle: OpenStreetMap via Backend-Proxy.
struct TourDiscoveryView: View {
    @Environment(AuthViewModel.self) private var auth

    @State private var activity: TourActivity = .wandern
    @State private var radiusKm: Double = 10
    @State private var searchText = ""
    @State private var center = CLLocationCoordinate2D(latitude: 47.37, longitude: 8.54) // Zürich
    /// Aktuelle Kartenmitte — wird nur bei Aktionen gelesen (Suche, „Hier
    /// suchen", Rundtour), darum kein @State: liegt im Kamera-Takt, damit
    /// das Verschieben der Karte den Bildschirm nicht neu berechnet
    private var cameraCenter: CLLocationCoordinate2D? { cameraTicker.center }
    @State private var camera: MapCameraPosition = .region(
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 47.37, longitude: 8.54),
                           span: MKCoordinateSpan(latitudeDelta: 0.15, longitudeDelta: 0.15)))

    @State private var tours: [Tour] = []
    @State private var isLoading = false
    /// Ladefehler der Tourenliste (ersetzt die Karten unten, mit „Erneut")
    @State private var error: String?
    /// Flüchtiger Hinweis (Suche, GPX, Ortung) — eigener Banner mit Schliessen
    @State private var notice: String?
    /// Laufende Touren-Anfrage — wird vor jeder neuen abgebrochen
    @State private var loadTask: Task<Void, Never>?
    /// Erstladen (Standort/Zürich) nur einmal, nicht bei jedem Wiedererscheinen
    @State private var didInitialLoad = false
    @State private var detailTour: Tour?
    @State private var showPlanSheet = false
    @State private var generatedDetail: TourDetail?
    @State private var showImporter = false
    @State private var showAssistant = false
    @State private var searchModel = LocationSearchModel()
    /// Exakter Punkt des letzten Suchtreffers (Pin auf der Karte)
    @State private var searchPin: LocationSearchModel.Place?
    /// Einmal-Ortung für „Wo bin ich?" — kein Dauer-GPS beim Kartenbetrachten
    @State private var locator = OneShotLocator()
    @State private var locationDenied = false
    @FocusState private var searchFocused: Bool

    // Routenplaner (T5): Punkte antippen → Route wird automatisch berechnet
    @State private var planner = RoutePlannerModel()
    @State private var isPlanning = false
    @State private var showDiscardAlert = false
    @State private var hasFittedRoute = false
    @Environment(RecordingLauncher.self) private var launcher
    /// Pin, dessen Aktionen gerade angeboten werden (Tipp auf den Pin)
    @State private var selectedPoint: PlannedPoint?
    // Meine Routen (Phase 3)
    @State private var showSavedRoutes = false
    @State private var showNameAlert = false
    @State private var routeName = ""
    @State private var saveAsNew = false
    @State private var saveError: String?
    /// Vorschlag des Assistenten, der eine ungespeicherte Planung ersetzen würde
    @State private var pendingPlan: RoutePlan?
    /// Taktgeber für die Pin-Ebene: zählt bei jeder Kamerabewegung hoch
    @State private var cameraTicker = MapCameraTicker()

    // Routen-Vorschau: die Route der gerade gewählten Tour-Karte wird auf
    // der Karte gezeichnet (Details werden nachgeladen und gecacht)
    @State private var visibleTourId: String?
    @State private var previewCache: [String: TourDetail] = [:]
    @State private var loadingPreviews: Set<String> = []

    private var isDemo: Bool { auth.clientId == "demo" }

    // Der Bildschirm ist in drei Teile zerlegt (Ebenen, Touren-Suche,
    // Routenplaner) — als ein einziger Ausdruck überfordert er den
    // Swift-Typprüfer.
    var body: some View {
        plannerPresentations(discoveryPresentations(layers))
    }

    /// Karte mit den schwebenden Bedienelementen.
    private var layers: some View {
        // Kacheln schweben über der Karte — sie bleibt zwischen den
        // Bedienelementen sichtbar (moderner Look, User-Wunsch 2026-08-25)
        ZStack(alignment: .top) {
            map

            VStack(spacing: AppSpacing.stack) {
                header

                if let notice {
                    NoticeBanner(message: notice) {
                        withAnimation { self.notice = nil }
                    }
                    .task(id: notice) {
                        // Hinweis verschwindet nach ein paar Sekunden von selbst
                        try? await Task.sleep(for: .seconds(6))
                        guard !Task.isCancelled else { return }
                        withAnimation { self.notice = nil }
                    }
                    .transition(.opacity)
                }

                // Live-Ortsvorschläge direkt unter der Suche
                if searchFocused && !searchModel.suggestions.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(searchModel.suggestions) { s in
                            suggestionRow(s)
                            if s.id != searchModel.suggestions.last?.id {
                                Divider().overlay(AppColor.border)
                            }
                        }
                    }
                    .background(AppColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.control))
                    .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                        .stroke(AppColor.border, lineWidth: 1))
                }
            }
            .padding(.horizontal, AppSpacing.screen)
            .padding(.top, AppSpacing.stack)

            // Tour-Karten unten, darüber rechts der Lokalisieren-Knopf
            VStack(spacing: 10) {
                Spacer()
                HStack(spacing: 10) {
                    Spacer()
                    if !isPlanning {
                        savedRoutesButton
                        planRouteButton
                    }
                    locateButton
                }
                .padding(.horizontal, AppSpacing.screen)
                if isPlanning {
                    RoutePlannerPanel(
                        model: planner,
                        onLocate: { locateAsStart() },
                        onFit: { fitRoute() },
                        onSave: { saveRoute(asNew: $0) },
                        onDetails: { generatedDetail = $0 },
                        onStart: { detail in
                            var route = detail.asRoute
                            route.waypoints = planner.coordinates
                            launcher.start(route)
                        })
                } else {
                    bottomCards
                }
            }
        }
    }

    /// Navigation, Werkzeugleiste und Dialoge der Touren-Suche.
    private func discoveryPresentations(_ content: some View) -> some View {
        content
        .navigationBarTitleDisplayMode(.inline)
        .alert("Kein Zugriff auf den Standort", isPresented: $locationDenied) {
            Button("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Erlaube SIHLTRAINING in den Einstellungen den Standortzugriff, um Touren in deiner Nähe zu finden.")
        }
        .toolbar {
            // Touren-Assistent (C1): Wunschtour beschreiben → Route
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAssistant = true } label: {
                    Image(systemName: "sparkles")
                        .font(.subheadline)
                        .foregroundStyle(AppColor.brass)
                }
                .accessibilityLabel("Touren-Assistent")
            }
            // GPX-Import (T4) — z.B. aus Komoot exportierte Touren
            ToolbarItem(placement: .topBarTrailing) {
                Button { showImporter = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down").font(.subheadline)
                        Text("GPX").font(.footnote.weight(.medium))
                    }
                    .foregroundStyle(AppColor.muted)
                }
                .accessibilityLabel("GPX importieren")
            }
        }
        .task {
            guard !didInitialLoad else { return }
            didInitialLoad = true
            if locator.isAuthorized {
                // Bereits erlaubt: still am eigenen Standort starten statt in Zürich
                // (im Planungsmodus die Karte nicht wegziehen)
                locator.locate { outcome in
                    if case .located(let c) = outcome, !isPlanning { moveTo(c) } else { reload() }
                }
            } else {
                reload()
            }
        }
        .navigationDestination(item: $detailTour) { tour in
            TourDetailView(tour: tour)
        }
        .navigationDestination(item: $generatedDetail) { detail in
            TourDetailView(detail: detail)
        }
        // „Tour starten" von irgendwo: Sheets schliessen, der Tab-Container
        // wechselt auf „Start" (Planer bleibt mit seinen Punkten erhalten)
        .onChange(of: launcher.requestCount) { _, _ in
            showAssistant = false
            showSavedRoutes = false
        }
        .sheet(isPresented: $showPlanSheet) {
            PlanTourSheet(activity: activity.roundtrip, isDemo: isDemo,
                          center: cameraCenter ?? center) { detail in
                // Sheet inzwischen weggewischt → Ergebnis verwerfen
                guard showPlanSheet else { return }
                showPlanSheet = false
                if let detail { generatedDetail = detail }
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [UTType(filenameExtension: "gpx") ?? .xml]) { result in
            if case .success(let url) = result, let detail = TourUseCases().readGPX(url: url) {
                generatedDetail = detail
            } else {
                notice = "GPX-Datei konnte nicht gelesen werden."
            }
        }
    }

    /// Dialoge, Listen und Reaktionen des Routenplaners (inkl. Assistent).
    private func plannerPresentations(_ content: some View) -> some View {
        content
        .sheet(isPresented: $showSavedRoutes) {
            SavedRoutesSheet(
                repository: TourUseCases().savedRoutes(clientId: auth.clientId, isDemo: isDemo),
                onOpen: { detail in
                    showSavedRoutes = false
                    generatedDetail = detail
                },
                onEdit: { route in
                    showSavedRoutes = false
                    enterPlanning()
                    planner.load(route)
                })
        }
        .alert("Route speichern", isPresented: $showNameAlert) {
            TextField("Name", text: $routeName)
            Button("Speichern") { performSave(name: routeName, asNew: saveAsNew) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die Route erscheint unter „Meine Routen“ und ist nur für dich sichtbar.")
        }
        .alert("Speichern fehlgeschlagen", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
        .alert("Planung verwerfen?", isPresented: $showDiscardAlert) {
            Button("Verwerfen", role: .destructive) { exitPlanning() }
            Button("Weiter planen", role: .cancel) {}
        } message: {
            Text("Die gesetzten Punkte und die berechnete Route gehen verloren.")
        }
        .confirmationDialog(
            selectedPoint.map { planner.label(of: $0) } ?? "",
            isPresented: Binding(get: { selectedPoint != nil },
                                 set: { if !$0 { selectedPoint = nil } }),
            titleVisibility: .visible,
            presenting: selectedPoint
        ) { point in
            Button("Punkt löschen", role: .destructive) { planner.remove(point) }
            if planner.points.count >= 2 {
                Button("Richtung umkehren") { planner.reverse() }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { point in
            Text(planner.isFlagged(point)
                 ? "Dieser Punkt liegt abseits der Wege. Zum Verschieben den Pin ziehen."
                 : "Zum Verschieben den Pin ziehen.")
        }
        .onChange(of: planner.result?.id) { _, id in
            // Beim ersten Ergebnis die ganze Route zeigen — danach nicht mehr
            // eingreifen, der Nutzer bewegt die Karte selbst
            guard id != nil, !hasFittedRoute else { return }
            hasFittedRoute = true
            fitRoute()
        }
        .onChange(of: planner.points.isEmpty) { _, empty in
            // Nach „Alles löschen" darf die nächste Route wieder eingepasst werden
            if empty { hasFittedRoute = false }
        }
        .onAppear { planner.resumeIfNeeded() }
        .onDisappear { planner.cancelPending() }
        .sheet(isPresented: $showAssistant) {
            // Phase 4: Empfehlung des Assistenten im Planer öffnen
            TourAssistantView(onPlan: { plan in
                showAssistant = false
                if isPlanning && planner.points.count >= 2 && !planner.isSaved {
                    pendingPlan = plan   // erst nachfragen — sonst ginge Arbeit verloren
                } else {
                    openInPlanner(plan)
                }
            })
        }
        .alert("Aktuelle Planung ersetzen?", isPresented: Binding(
            get: { pendingPlan != nil }, set: { if !$0 { pendingPlan = nil } }),
               presenting: pendingPlan) { plan in
            Button("Ersetzen", role: .destructive) { openInPlanner(plan) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Die ungespeicherten Punkte im Planer werden durch den Vorschlag des Assistenten ersetzt.")
        }
    }

    // MARK: Kopfzeile (Kacheln — Suche, Aktivität, Filter + Rundtour)

    private var header: some View {
        VStack(spacing: AppSpacing.stack) {
            // Suche vollbreit
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(AppColor.muted)
                TextField("Ort oder Region suchen", text: $searchText)
                    .font(.subheadline)
                    .foregroundStyle(AppColor.text)
                    .submitLabel(.search)
                    // Ortsnamen nicht „korrigieren" — aus „strasse" wurde sonst
                    // „straße" und die Suche traf einen anderen Ort
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.words)
                    .focused($searchFocused)
                    .onSubmit { searchLocation() }
                    .onChange(of: searchText) { _, text in
                        searchModel.update(query: text, near: cameraCenter ?? center)
                        if text.isEmpty { searchPin = nil }
                    }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        searchModel.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(AppColor.muted)
                    }
                    .accessibilityLabel("Suche löschen")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.card)
                .stroke(AppColor.border, lineWidth: 1))

            if isPlanning {
                planningBar
            } else {
                discoveryControls
            }
        }
    }

    /// Kopfzeile im Planungsmodus: Abbrechen · Titel + Hinweis · Punktezähler.
    private var planningBar: some View {
        HStack(spacing: 10) {
            Button {
                // Rückfrage nur, wenn ungespeicherte Arbeit verloren ginge
                if planner.points.count >= 2 && !planner.isSaved {
                    showDiscardAlert = true
                } else {
                    exitPlanning()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.app(13, weight: .semibold))
                    .foregroundStyle(AppColor.text)
                    .frame(width: 36, height: 36)
                    .background(AppColor.surface2, in: Circle())
                    .touchTarget(visibleHeight: 36)
            }
            .accessibilityLabel("Planung abbrechen")

            VStack(alignment: .leading, spacing: 2) {
                Text(planner.savedRoute?.name ?? "Route planen")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColor.text)
                    .lineLimit(1)
                Text(planner.hint)
                    .font(.caption)
                    .foregroundStyle(AppColor.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text("\(planner.points.count)/\(RoutePlannerModel.maxPoints)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(AppColor.muted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.card)
            .stroke(AppColor.border, lineWidth: 1))
    }

    /// Aktivität + Filterzeile der Touren-Suche.
    private var discoveryControls: some View {
        VStack(spacing: AppSpacing.stack) {
            // Aktivität (scrollbar — sechs Routentypen)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TourActivity.allCases) { a in
                        activityChip(a)
                    }
                }
                .padding(.horizontal, AppSpacing.screen)
            }
            .padding(.horizontal, -AppSpacing.screen)

            // Filterzeile: Radius · Hier suchen · Rundtour (der eine CTA) —
            // bewusst kompakter als die Standard-Masse, damit alle drei
            // Kacheln auf 402-pt-Geräten einzeilig bleiben
            HStack(spacing: 8) {
                filterChips

                Spacer(minLength: 0)

                Button {
                    showPlanSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill").font(.subheadline)
                        Text("Rundtour").font(.footnote.bold())
                    }
                    .lineLimit(1)
                    .foregroundStyle(AppColor.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(minHeight: AppSpacing.touch)
                    .background(AppColor.cta, in: RoundedRectangle(cornerRadius: AppRadius.control))
                    .fixedSize()
                }
            }
        }
    }

    @ViewBuilder
    private var filterChips: some View {
        Menu {
            ForEach([5.0, 10, 25], id: \.self) { r in
                Button("in \(Int(r)) km Umkreis") { radiusKm = r; reload() }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "scope").font(.caption)
                Text("\(Int(radiusKm)) km").font(.footnote.weight(.medium))
                Image(systemName: "chevron.down").font(.app(10, weight: .semibold))
            }
            .foregroundStyle(AppColor.text)
            .padding(.horizontal, 12)
            .frame(height: AppSpacing.touch)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                .stroke(AppColor.border, lineWidth: 1))
            .fixedSize()
        }

        // Kartenmitte übernehmen — ruhiger Kontext-Chip, kein zweiter CTA
        Button {
            if let c = cameraCenter { center = c }
            reload()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.counterclockwise").font(.caption)
                Text("Hier suchen").font(.footnote.weight(.medium))
            }
            .foregroundStyle(AppColor.text)
            .padding(.horizontal, 12)
            .frame(height: AppSpacing.touch)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                .stroke(AppColor.border, lineWidth: 1))
            .fixedSize()
        }
    }

    /// Einstieg in den Routenplaner (T5): Karten-Aktion neben „Lokalisieren“ —
    /// ruhiger Kontext-Chip, kein zweiter CTA neben der Rundtour.
    private var planRouteButton: some View {
        Button {
            enterPlanning()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.app(13, weight: .semibold))
                Text("Route planen").font(.footnote.weight(.medium))
            }
            .foregroundStyle(AppColor.text)
            .padding(.horizontal, 14)
            .frame(height: AppSpacing.touch)
            .background(AppColor.surface, in: Capsule())
            .overlay(Capsule().stroke(AppColor.border, lineWidth: 1))
        }
        .accessibilityLabel("Route planen: Start, Zwischenpunkte und Ziel auf der Karte setzen")
    }

    /// „Meine Routen" — gespeicherte Planungen öffnen, bearbeiten, löschen.
    private var savedRoutesButton: some View {
        Button {
            showSavedRoutes = true
        } label: {
            Image(systemName: "bookmark")
                .font(.app(15, weight: .semibold))
                .foregroundStyle(AppColor.text)
                .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                .background(AppColor.surface, in: Circle())
                .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
        }
        .accessibilityLabel("Meine Routen")
    }

    /// Vorschlag des Assistenten in den Planer laden (Phase 4).
    private func openInPlanner(_ plan: RoutePlan) {
        if !isPlanning { enterPlanning() }
        hasFittedRoute = false
        planner.load(plan)
    }

    // MARK: Meine Routen

    /// Lesezeichen im Planer: eine geladene Route wird direkt ersetzt,
    /// eine neue (oder „als neue speichern") fragt zuerst nach dem Namen.
    private func saveRoute(asNew: Bool) {
        if let saved = planner.savedRoute, !asNew {
            performSave(name: saved.name, asNew: false)
        } else {
            routeName = asNew ? "\(planner.savedRoute?.name ?? planner.suggestedName) (Kopie)"
                              : planner.suggestedName
            saveAsNew = asNew
            showNameAlert = true
        }
    }

    private func performSave(name: String, asNew: Bool) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            saveError = await planner.save(name: trimmed.isEmpty ? planner.suggestedName : trimmed,
                                           asNew: asNew)
        }
    }

    // MARK: Planungsmodus

    private func enterPlanning() {
        planner.reset()   // frische Planung — nichts aus einer früheren hängt nach
        planner.clientId = auth.clientId
        planner.isDemo = isDemo
        planner.setActivity(activity.roundtrip)
        hasFittedRoute = false
        searchFocused = false
        withAnimation(.easeInOut(duration: 0.25)) { isPlanning = true }
    }

    private func exitPlanning() {
        planner.reset()
        notice = nil
        hasFittedRoute = false
        withAnimation(.easeInOut(duration: 0.25)) { isPlanning = false }
    }

    /// Karte so legen, dass die ganze Route zwischen Kopfzeile und Panel liegt.
    private func fitRoute() {
        guard let region = planner.fitRegion else { return }
        withAnimation(.easeInOut(duration: 0.6)) { camera = .region(region) }
    }

    /// „Mein Standort als Start“ — ein Fix, Karte dorthin, Start setzen.
    private func locateAsStart() {
        locator.locate { outcome in
            switch outcome {
            case .located(let c):
                planner.setStart(c)
                withAnimation(.easeInOut(duration: 0.6)) {
                    camera = .region(MKCoordinateRegion(
                        center: c, span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
                }
            case .denied: locationDenied = true
            case .failed: planner.report("Standort gerade nicht verfügbar.")
            }
        }
    }

    // MARK: Karte

    private var previewDetail: TourDetail? {
        visibleTourId.flatMap { previewCache[$0] }
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera) {
                // Eigene Position (blauer Punkt), sobald die Ortung erlaubt ist
                UserAnnotation()
                if isPlanning {
                    plannerContent
                } else {
                    discoveryContent
                }
                // Suchtreffer: Pin auf der exakten Koordinate. Im
                // Planungsmodus setzt ein Tipp darauf genau diesen Punkt.
                if let pin = searchPin {
                    Annotation(pin.name, coordinate: pin.coordinate, anchor: .bottom) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.app(28))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(AppColor.white, AppColor.blue)
                            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                            .frame(width: 44, height: 44, alignment: .bottom)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if isPlanning { planner.add(pin.coordinate) }
                            }
                            .accessibilityLabel("Suchtreffer \(pin.name)")
                            .accessibilityAddTraits(isPlanning ? .isButton : [])
                            .accessibilityHint(isPlanning ? "Setzt hier einen Routenpunkt" : "")
                    }
                }
            }
            .onTapGesture { position in
                // Nur im Planungsmodus: Tipp auf die Linie fügt dort einen
                // Zwischenpunkt ein, jeder andere Tipp hängt einen Punkt an
                guard isPlanning, let c = proxy.convert(position, from: .local) else { return }
                if let vertex = lineVertex(near: position, proxy: proxy) {
                    planner.insert(c, at: planner.insertIndex(afterLineVertex: vertex))
                } else {
                    planner.add(c)
                }
            }
            // Ein laufender Takt für beides: Kartenmitte merken und die
            // Pin-Ebene nachführen (eigenes Observable — der Rest des
            // Bildschirms rechnet dabei nicht neu)
            .onMapCameraChange(frequency: .continuous) { context in
                cameraTicker.center = context.region.center
                cameraTicker.tick &+= 1
            }
            .overlay {
                if isPlanning {
                    PlannerPinsOverlay(proxy: proxy, planner: planner, ticker: cameraTicker) {
                        selectedPoint = $0
                    }
                }
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Trifft der Tipp die Routenlinie (bzw. die Luftlinie, solange keine
    /// Route da ist)? Liefert den Stützpunkt-Index VOR der getroffenen
    /// Stelle, sonst nil. Gemessen wird in Bildschirmpunkten, damit die
    /// Trefferbreite bei jedem Zoom gleich bleibt.
    private func lineVertex(near tap: CGPoint, proxy: MapProxy) -> Int? {
        guard planner.points.count >= 2 else { return nil }
        let line = planner.result?.segments.first ?? planner.straightLine
        let hitRadius: CGFloat = 18
        var best: (index: Int, distance: CGFloat)?
        var previous: CGPoint?
        for (i, coordinate) in line.enumerated() {
            guard let point = proxy.convert(coordinate, to: .local) else { previous = nil; continue }
            if let a = previous {
                let dx = point.x - a.x, dy = point.y - a.y
                let len2 = dx * dx + dy * dy
                let t = len2 == 0 ? 0 : max(0, min(1, ((tap.x - a.x) * dx + (tap.y - a.y) * dy) / len2))
                let d = hypot(tap.x - (a.x + t * dx), tap.y - (a.y + t * dy))
                if d <= hitRadius, d < (best?.distance ?? .infinity) { best = (i - 1, d) }
            }
            previous = point
        }
        return best?.index
    }

    /// Planungsmodus: Luftlinien (gestrichelt, solange keine Route da ist)
    /// bzw. die berechnete Route in der Track-Farbe. Die Pins liegen als
    /// eigene Ebene darüber (`PlannerPinsOverlay`), damit sie ziehbar sind.
    @MapContentBuilder
    private var plannerContent: some MapContent {
        if let route = planner.result {
            ForEach(route.segments.indices, id: \.self) { i in
                MapPolyline(coordinates: route.segments[i])
                    .stroke(AppColor.track, lineWidth: 4)
            }
        } else if planner.points.count >= 2 {
            MapPolyline(coordinates: planner.straightLine)
                .stroke(AppColor.muted, style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
        }
    }

    /// Touren-Suche: Vorschau der gewählten Tour + Marker.
    @MapContentBuilder
    private var discoveryContent: some MapContent {
            // Routenverlauf der gewählten Tour (blau = betrachtete Route)
            if let preview = previewDetail {
                ForEach(preview.segments.indices, id: \.self) { i in
                    MapPolyline(coordinates: preview.segments[i])
                        .stroke(AppColor.blue.opacity(0.9), lineWidth: 3)
                }
            }
            ForEach(tours) { tour in
                Annotation(tour.name, coordinate:
                            CLLocationCoordinate2D(latitude: tour.lat, longitude: tour.lon)) {
                    ZStack {
                        Circle().fill(AppColor.surface).frame(width: 34, height: 34)
                            .overlay(Circle().stroke(AppColor.primary, lineWidth: 2))
                        Image(systemName: tourActivityIcon(tour.activity))
                            .font(.app(15))
                            .foregroundStyle(AppColor.primary)
                    }
                    // 44-pt-Tap-Ziel (Apple-Minimum) bei 34-pt-Optik
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .onTapGesture { detailTour = tour }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tour.name)
                    .accessibilityAddTraits(.isButton)
                }
            }
    }

    private func activityChip(_ a: TourActivity) -> some View {
        let selected = activity == a
        return Button {
            guard activity != a else { return }
            activity = a
            reload()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: a.icon).font(.app(13))
                Text(a.label).font(.footnote.weight(selected ? .bold : .medium))
            }
            .foregroundStyle(selected ? AppColor.white : AppColor.muted)
            .padding(.horizontal, 14)
            .frame(height: AppSpacing.touch)
            .background(selected ? AppColor.primary : AppColor.surface,
                        in: RoundedRectangle(cornerRadius: AppRadius.control))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                .stroke(selected ? AppColor.primary : AppColor.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Karten unten

    @ViewBuilder
    private var bottomCards: some View {
        if isLoading {
            HStack(spacing: 10) {
                ProgressView().tint(AppColor.primary)
                Text("Lade Touren — die erste Suche in einem Gebiet kann bis zu einer halben Minute dauern…")
                    .font(.caption)
                    .foregroundStyle(AppColor.muted)
            }
            .padding(12)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
            .padding(.horizontal, AppSpacing.screen)
            .padding(.bottom, 16)
        } else if let error {
            HStack(spacing: 8) {
                InlineErrorBanner(message: error)
                Button("Erneut") { reload() }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(AppColor.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
                    .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                        .stroke(AppColor.border, lineWidth: 1))
                    .accessibilityLabel("Touren erneut laden")
            }
            .padding(.horizontal, AppSpacing.screen)
            .padding(.bottom, 16)
        } else if tours.isEmpty {
            Text("In diesem Gebiet wurde nichts gefunden.")
                .font(.footnote)
                .foregroundStyle(AppColor.muted)
                .padding(12)
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
                .padding(.horizontal, AppSpacing.screen)
                .padding(.bottom, 16)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AppSpacing.stack) {
                    ForEach(tours.prefix(25)) { tour in
                        tourCard(tour)
                            .id(tour.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, AppSpacing.screen)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $visibleTourId)
            .padding(.bottom, 16)
            .onChange(of: visibleTourId) { _, id in
                loadPreview(for: id)
            }
            .onAppear {
                if visibleTourId == nil { visibleTourId = tours.first?.id }
                loadPreview(for: visibleTourId)
            }
        }
    }

    private func tourCard(_ tour: Tour) -> some View {
        Button { detailTour = tour } label: { tourCardLabel(tour) }
            .buttonStyle(.plain)
    }

    private func tourCardLabel(_ tour: Tour) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let diff = tour.difficulty {
                    Text(diff)
                        .font(.app(10, weight: .bold))
                        .foregroundStyle(AppColor.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(AppColor.primaryDark)
                        .clipShape(Capsule())
                }
                if let net = tour.networkLabel {
                    Text(net)
                        .font(.app(10, weight: .medium))
                        .foregroundStyle(AppColor.brass)
                }
                Spacer()
            }
            Text(tour.name)
                .font(.subheadline.bold())
                .foregroundStyle(AppColor.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: 8) {
                if let min = tour.durationMin {
                    Label(TourFormat.duration(min), systemImage: "clock")
                }
                if let km = tour.distanceKm {
                    Label(TourFormat.distance(km), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }
            .font(.caption)
            .foregroundStyle(AppColor.muted)
        }
        .padding(AppSpacing.card)
        .frame(width: 260, alignment: .leading)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.card).stroke(AppColor.border, lineWidth: 1))
        .contentShape(Rectangle())
    }

    // MARK: Daten

    private func reload() {
        // Ältere Anfrage abbrechen — sonst überschreibt eine späte Antwort
        // (z.B. Joggen) die neuere (MTB)
        loadTask?.cancel()
        loadTask = nil
        error = nil
        visibleTourId = nil
        previewCache = [:]
        if isDemo {
            isLoading = false
            tours = TourUseCases().demoTours(activity: activity)
            visibleTourId = tours.first?.id
            loadPreview(for: visibleTourId)
            return
        }
        guard let clientId = auth.clientId else { isLoading = false; return }
        isLoading = true
        let lat = center.latitude, lon = center.longitude
        let radius = radiusKm, act = activity
        loadTask = Task {
            do {
                let result = try await TourUseCases().tours(
                    clientId: clientId, lat: lat, lon: lon, radiusKm: radius, activity: act)
                guard !Task.isCancelled else { return }
                tours = result
                visibleTourId = tours.first?.id
                loadPreview(for: visibleTourId)
            } catch {
                guard !Task.isCancelled else { return }
                tours = []
                self.error = "Touren konnten nicht geladen werden."
            }
            isLoading = false
        }
    }

    private func suggestionRow(_ s: LocationSearchModel.Suggestion) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "mappin.and.ellipse")
                .font(.subheadline)
                .foregroundStyle(AppColor.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppColor.text)
                    .lineLimit(1)
                if !s.subtitle.isEmpty {
                    Text(s.subtitle)
                        .font(.caption)
                        .foregroundStyle(AppColor.muted)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { select(s) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// Vorschlag übernehmen: auflösen, Karte zentrieren, Touren laden.
    private func select(_ s: LocationSearchModel.Suggestion) {
        searchFocused = false
        searchText = s.title
        searchModel.clear()
        Task {
            guard let place = await searchModel.resolve(s) else {
                notice = "Ort konnte nicht geladen werden."
                return
            }
            show(place)
        }
    }

    /// Suchtreffer anzeigen: Pin auf die exakte Koordinate, Karte so nah
    /// heran, wie es zur Grösse des Treffers passt.
    private func show(_ place: LocationSearchModel.Place) {
        searchPin = place
        moveTo(place.coordinate, span: place.span)
    }

    /// Detail der gewählten Tour laden und als Karten-Vorschau zeichnen.
    private func loadPreview(for id: String?) {
        guard let id, previewCache[id] == nil, !loadingPreviews.contains(id) else { return }
        if isDemo {
            previewCache[id] = TourUseCases().demoDetail(id)
            return
        }
        guard let clientId = auth.clientId else { return }
        loadingPreviews.insert(id)
        Task {
            if let detail = try? await TourUseCases().detail(clientId: clientId, tourId: id) {
                previewCache[id] = detail
            }
            loadingPreviews.remove(id)
        }
    }

    /// Fallback für die „Suchen“-Taste ohne gewählten Vorschlag.
    private func searchLocation() {
        // Der oberste Vorschlag ist genauer als die Freitext-Suche
        // … aber nur, wenn er zum aktuellen Text gehört
        if let top = searchModel.topSuggestion(for: searchText) {
            select(top)
            return
        }
        searchFocused = false
        searchModel.clear()
        let query = searchText
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task {
            guard let place = await searchModel.search(query, near: center) else {
                notice = "„\(query)“ wurde nicht gefunden."
                return
            }
            show(place)
        }
    }

    /// „Wo bin ich?" — fragt bei Bedarf die Berechtigung an, holt EINEN Fix,
    /// zentriert die Karte dort und lädt die Touren der Umgebung.
    private var locateButton: some View {
        Button {
            locateMe()
        } label: {
            Group {
                if locator.isLocating {
                    ProgressView().tint(AppColor.primary).scaleEffect(0.8)
                } else {
                    Image(systemName: locator.isAuthorized ? "location.fill" : "location")
                        .font(.app(15, weight: .semibold))
                        .foregroundStyle(locator.isAuthorized ? AppColor.primary : AppColor.muted)
                }
            }
            .frame(width: AppSpacing.touch, height: AppSpacing.touch)
            .background(AppColor.surface, in: Circle())
            .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
        }
        .disabled(locator.isLocating)
        .accessibilityLabel("Eigenen Standort anzeigen")
    }

    private func locateMe() {
        locator.locate { outcome in
            switch outcome {
            case .located(let c): moveTo(c, span: 0.02)
            case .denied:         locationDenied = true
            case .failed:         notice = "Standort gerade nicht verfügbar."
            }
        }
    }

    /// Karte zentrieren und Touren neu laden. `span` in Grad: 0.15 ≈ 15 km
    /// (Start, zeigt den 10-km-Suchradius), 0.02 ≈ 2 km (eigener Standort);
    /// Suchtreffer bringen ihren eigenen, zur Treffergrösse passenden Wert mit.
    private func moveTo(_ c: CLLocationCoordinate2D, span: Double = 0.15) {
        center = c
        withAnimation(.easeInOut(duration: 0.6)) {
            camera = .region(MKCoordinateRegion(
                center: c,
                span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)))
        }
        reload()
    }
}


// MARK: - PlannerPinsOverlay

/// Zählt Kamerabewegungen der Karte — nur Views, die `tick` lesen, werden
/// dabei neu gezeichnet.
@Observable
final class MapCameraTicker {
    var tick = 0
    /// Kartenmitte der letzten Kamerabewegung (nicht beobachtet)
    @ObservationIgnored var center: CLLocationCoordinate2D?
}

/// Die Planer-Pins als Ebene über der Karte. Karten-Annotationen nehmen
/// in SwiftUI nur Tipps an, keine Zieh-Gesten — darum werden die Pins hier
/// selbst an ihre Bildschirmposition gesetzt und folgen der Karte über den
/// Kamera-Takt. Tipp = Aktionen, Ziehen = Punkt verschieben.
private struct PlannerPinsOverlay: View {
    let proxy: MapProxy
    let planner: RoutePlannerModel
    let ticker: MapCameraTicker
    let onSelect: (PlannedPoint) -> Void

    @State private var draggingID: UUID?
    /// Versatz zwischen Finger und Pin-Mitte beim Greifen
    @State private var grabOffset: CGSize = .zero
    /// Läuft gerade eine Zieh-Geste? Fällt auch dann auf false zurück, wenn
    /// das System die Geste abbricht (Anruf, App-Wechsel) — `onEnded`
    /// käme in dem Fall nie
    @GestureState private var isDragging = false

    private static let space = "plannerPins"

    var body: some View {
        let _ = ticker.tick   // Karte bewegt sich → Positionen neu bestimmen
        ZStack {
            ForEach(planner.points) { point in
                if let position = proxy.convert(point.coordinate, to: .local) {
                    pin(point, at: position)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(name: Self.space)
        .onChange(of: isDragging) { _, dragging in
            // Ende ODER Abbruch der Geste: Pin absetzen und neu rechnen
            guard !dragging, draggingID != nil else { return }
            draggingID = nil
            planner.finishMove()
        }
    }

    private func pin(_ point: PlannedPoint, at position: CGPoint) -> some View {
        RoutePinView(role: planner.role(of: point),
                     flagged: planner.isFlagged(point),
                     lifted: draggingID == point.id,
                     label: planner.label(of: point))
            .onTapGesture { onSelect(point) }
            .accessibilityAddTraits(.isButton)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
                    .updating($isDragging) { _, state, _ in state = true }
                    .onChanged { value in
                        if draggingID != point.id {
                            draggingID = point.id
                            // Der Finger greift selten genau die Mitte — den
                            // Versatz merken, damit der Pin nicht springt
                            grabOffset = CGSize(width: position.x - value.startLocation.x,
                                                height: position.y - value.startLocation.y)
                        }
                        let target = CGPoint(x: value.location.x + grabOffset.width,
                                             y: value.location.y + grabOffset.height)
                        if let c = proxy.convert(target, from: .local) {
                            planner.move(point, to: c)
                        }
                    }
            )
            .position(position)
            .zIndex(draggingID == point.id ? 1 : 0)
    }
}

// MARK: - PlanTourSheet (T4: Rundtouren-Generator)

private struct PlanTourSheet: View {
    @Environment(AuthViewModel.self) private var auth
    let activity: RoundtripActivity
    let isDemo: Bool
    let center: CLLocationCoordinate2D
    let onDone: (TourDetail?) -> Void

    @State private var distanceKm: Double = 10
    @State private var chosenActivity: RoundtripActivity
    @State private var isGenerating = false
    @State private var error: String?
    /// Laufende Berechnung — wird beim Wegwischen abgebrochen
    @State private var generateTask: Task<Void, Never>?

    init(activity: RoundtripActivity, isDemo: Bool,
         center: CLLocationCoordinate2D, onDone: @escaping (TourDetail?) -> Void) {
        self.activity = activity
        self.isDemo = isDemo
        self.center = center
        self.onDone = onDone
        _chosenActivity = State(initialValue: activity)
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            VStack(alignment: .leading, spacing: AppSpacing.stack) {
                Text("Rundtour planen")
                    .font(.headline)
                    .foregroundStyle(AppColor.text)
                    .padding(.top, 20)

                Text("Startpunkt ist die aktuelle Kartenmitte. Die Route führt als Runde dorthin zurück.")
                    .font(.footnote)
                    .foregroundStyle(AppColor.muted)

                // Aktivität — gleiches Kachel-Schema wie Discovery/Aufzeichnung
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(RoundtripActivity.allCases) { a in
                            choice(a)
                        }
                    }
                    .padding(.horizontal, AppSpacing.screen)
                }
                .padding(.horizontal, -AppSpacing.screen)

                // Distanz
                VStack(alignment: .leading, spacing: 6) {
                    Text("Gewünschte Distanz: \(Int(distanceKm)) km")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppColor.text)
                    Slider(value: $distanceKm, in: 3...40, step: 1)
                        .tint(AppColor.primary)
                }
                .padding(AppSpacing.card)
                .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))

                if let error {
                    InlineErrorBanner(message: error)
                }

                Button(isGenerating ? "Route wird berechnet…" : "Rundtour erstellen") { generate() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isGenerating)

                Text("Routing: BRouter auf OpenStreetMap-Daten — inklusive Höhenmeter.")
                    .font(.caption)
                    .foregroundStyle(AppColor.muted)
                    .frame(maxWidth: .infinity, alignment: .center)

                Spacer()
            }
            .padding(.horizontal, AppSpacing.screen)
        }
        .presentationDetents([.height(420)])
        .presentationDragIndicator(.visible)
        .onDisappear {
            generateTask?.cancel()
            generateTask = nil
        }
    }

    private func choice(_ a: RoundtripActivity) -> some View {
        let selected = chosenActivity == a
        return Button { chosenActivity = a } label: {
            HStack(spacing: 6) {
                Image(systemName: a.icon).font(.app(13))
                Text(a.label).font(.footnote.weight(selected ? .bold : .medium))
            }
            .foregroundStyle(selected ? AppColor.white : AppColor.muted)
            .padding(.horizontal, 14)
            .frame(height: AppSpacing.touch)
            .background(selected ? AppColor.primary : AppColor.surface,
                        in: RoundedRectangle(cornerRadius: AppRadius.control))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                .stroke(selected ? AppColor.primary : AppColor.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func generate() {
        error = nil
        if isDemo {
            onDone(TourUseCases().demoRoundtrip(lat: center.latitude, lon: center.longitude,
                                             distanceKm: distanceKm, activity: chosenActivity))
            return
        }
        guard let clientId = auth.clientId else { return }
        isGenerating = true
        generateTask?.cancel()
        generateTask = Task {
            do {
                let detail = try await TourUseCases().roundtrip(
                    clientId: clientId, lat: center.latitude, lon: center.longitude,
                    distanceKm: distanceKm, activity: chosenActivity)
                // Sheet inzwischen geschlossen → Ergebnis nicht mehr öffnen
                guard !Task.isCancelled else { return }
                isGenerating = false
                if let detail {
                    onDone(detail)
                } else {
                    error = "Keine Route gefunden — anderen Startpunkt versuchen."
                }
            } catch {
                guard !Task.isCancelled else { return }
                isGenerating = false
                self.error = "Route konnte nicht berechnet werden."
            }
        }
    }
}

// MARK: - NoticeBanner

/// Flüchtiger Hinweis über der Karte (Suche, GPX, Ortung) — getrennt vom
/// Ladefehler der Tourenliste, mit eigenem Schliessen-Knopf.
private struct NoticeBanner: View {
    let message: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(AppColor.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(AppColor.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.app(12, weight: .semibold))
                    .foregroundStyle(AppColor.muted)
                    .frame(width: AppSpacing.touch, height: 32)
                    .touchTarget(visibleHeight: 32)
            }
            .accessibilityLabel("Hinweis schliessen")
        }
        .padding(.leading, 12)
        .padding(.vertical, 4)
        .padding(.trailing, 4)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
            .stroke(AppColor.border, lineWidth: 1))
    }
}
