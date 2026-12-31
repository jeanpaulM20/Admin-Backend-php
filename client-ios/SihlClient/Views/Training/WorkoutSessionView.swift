import SwiftUI
import AVFoundation
import MapKit
import PhotosUI

// MARK: - WorkoutSessionView (Live-Aufnahme + Zusammenfassung)

struct WorkoutSessionView: View {
    @Environment(AuthViewModel.self) private var auth
    let recorder: WorkoutRecorder
    let isDemo: Bool
    let onDone: () -> Void

    @State private var confirmStop = false
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var confirmDiscard = false
    @State private var routeToast: AppToast?
    @State private var wasOffRoute = false
    @State private var showArrival = false
    @State private var voiceEnabled = RouteVoice.shared.isEnabled

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()
            Group {
                if recorder.phase == .finished {
                    summary
                } else {
                    liveView
                }
            }
            .windowControlsClearance()
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        // Off-Route-Hinweis (T3/5.2): Toast + Haptik bei Verlassen/Wiederfinden
        .onChange(of: recorder.isOffRoute) { _, off in
            if off {
                wasOffRoute = true
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                routeToast = AppToast(
                    message: "≈\(Int(recorder.offRouteDistance)) m neben der Route",
                    style: .neutral)
            } else if wasOffRoute {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                routeToast = AppToast(message: "Zurück auf der Route", style: .success)
            }
        }
        // Abbiegehinweise (5.3): Haptik am Abbiegepunkt, Sprache auf Wunsch
        .onChange(of: recorder.hintCue) { _, cue in
            guard let cue else { return }
            switch cue.stage {
            case .far:  RouteVoice.shared.speak("In \(Int(recorder.nextHintDistance / 10) * 10) Metern \(cue.hint.phrase)")
            case .near: RouteVoice.shared.speak("Jetzt \(cue.hint.phrase)")
            case .now:  UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        }
        // Sprache endet mit der Aufzeichnung — nicht bei onDisappear, das
        // auch beim Öffnen der Kamera (fullScreenCover) feuert
        .onChange(of: recorder.phase) { _, phase in
            if phase == .finished { RouteVoice.shared.stop() }
        }
        // Kein Sensor gespeichert: ohne Puls weiter, Hinweis wo man ihn hinzufügt
        .onChange(of: recorder.hrState) { _, state in
            if state == .noSavedStrap {
                routeToast = AppToast(message: "Ohne Puls — Sensor in Profil → Sensoren hinzufügen",
                                      style: .neutral)
            }
        }
        // Ziel erreicht (5.2): Haptik, Banner auf der Karte bietet „Beenden"
        .onChange(of: recorder.arrived) { _, arrived in
            if arrived {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                showArrival = true
            }
        }
        .appToast($routeToast, bottomPadding: 100)
        // Kamera in jeder Phase erreichbar (auch während der Aufzeichnung
        // und in der Pause), nicht nur in der Zusammenfassung
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(image: $capturedImage,
                         onDismiss: { showCamera = false },
                         onFailure: { routeToast = AppToast(message: "Kein Bild erhalten — bitte erneut versuchen", style: .error) })
            .ignoresSafeArea()
        }
        // Verarbeitung im View-Lebenszyklus (nicht im Picker-Closure), damit
        // der State-Schreibzugriff garantiert die lebende View trifft
        .onChange(of: capturedImage) { _, image in
            guard let image else { return }
            capturedImage = nil
            attachPhoto(image)
            if recorder.phase != .finished {
                routeToast = AppToast(message: "Foto gespeichert", style: .success)
            }
        }
        // Das Präsentieren des Covers feuert onDisappear (Idle-Timer frei) —
        // während der Aufzeichnung soll der Bildschirm aber wach bleiben
        .onChange(of: showCamera) { _, open in
            if !open { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .alert("Kein Zugriff auf die Kamera", isPresented: $cameraDenied) {
            Button("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Erlaube SIHLTRAINING in den Einstellungen den Zugriff auf die Kamera. Du kannst stattdessen auch ein Foto aus der Mediathek auswählen.")
        }
    }

    /// Kamera erst nach geklärter Berechtigung öffnen: Ein abgelehnter
    /// Zugriff zeigte sonst nur einen schwarzen Picker — ohne Hinweis und
    /// ohne Weg zurück in die Einstellungen.
    private func openCamera() {
        // Ohne Kamera (Simulator) fällt der Picker auf die Mediathek zurück
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            showCamera = true; return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            // Nicht synchron im Tipp-Handler präsentieren, sondern im nächsten
            // Umlauf — sonst kann der Sucher schwarz bleiben
            DispatchQueue.main.async { showCamera = true }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                // Frisch erteilte Freigabe braucht einen Moment, bis der
                // Kamera-Stack sie kennt; sofortiges Präsentieren ergab einen
                // schwarzen Sucher beim allerersten Aufruf
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if granted { showCamera = true } else { cameraDenied = true }
                }
            }
        default:
            cameraDenied = true
        }
    }

    // Kamera-Führung der Live-Karte: folgt der Position, bis der User
    // die Karte selbst bewegt; der Zentrier-Button holt ihn zurück.
    @State private var followUser = true
    @State private var liveCamera: MapCameraPosition = .automatic
    @State private var showRouteFullscreen = false
    @State private var programmaticMove = false
    @State private var cameraHeading: Double = 0
    /// Kamera-Distanz in Metern — beim Folgen bleibt der vom User gewählte
    /// Zoom erhalten, nur Zentrum und Drehung werden nachgeführt.
    @State private var followDistance: Double = 1400
    /// Optionales Karten-Vollbild (per Button auf der Karte).
    @State private var mapFullscreen = false
    // Trainings-Galerie (F1): optionales Foto zur Einheit
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var showCamera = false
    /// Vom Kamera-Picker geliefertes Bild (per Binding), verarbeitet in onChange
    @State private var capturedImage: UIImage?
    /// Kamera vom Nutzer abgelehnt oder per Einschränkung gesperrt
    @State private var cameraDenied = false

    /// Für die Kartendarstellung reduzierte Koordinaten (Render-Kosten).
    private var displayCoordinates: [CLLocationCoordinate2D] {
        let coords = recorder.trackCoordinates
        guard coords.count > 600 else { return coords }
        let stride = coords.count / 500
        return coords.enumerated().compactMap { $0.offset % stride == 0 ? $0.element : nil }
    }

    // MARK: Live

    /// Karte dominiert bei Orientierungs-Aktivitäten (Wandern/Rad) —
    /// beim Joggen zählen die Werte, dort bleibt die Karte kompakt.
    private var mapDominant: Bool {
        recorder.activity.usesGPS && recorder.activity != .joggen
    }

    @ViewBuilder
    private var liveView: some View {
        Group {
            if recorder.activity.usesGPS && mapFullscreen {
                fullscreenLayout
            } else if mapDominant {
                expandedLayout
            } else {
                compactLayout
            }
        }
        .alert("Training beenden?", isPresented: $confirmStop) {
            Button("Weiter aufzeichnen", role: .cancel) {}
            Button("Beenden") { recorder.finish() }
        }
    }

    // MARK: Vollbild — Karte füllt alles, minimaler HUD (optional)

    private var fullscreenLayout: some View {
        liveMap
            .ignoresSafeArea(edges: .bottom)
            // Unten, damit oben Abbiege- und Ankunfts-Banner Platz haben
            .overlay(alignment: .bottom) {
                HStack(spacing: 10) {
                    Text(recorder.durationString)
                        .font(.app(15, weight: .heavy).monospacedDigit())
                        .foregroundStyle(AppColor.text)
                    Text("·").foregroundStyle(AppColor.muted)
                    Text(recorder.distanceString)
                        .font(.app(15, weight: .semibold).monospacedDigit())
                        .foregroundStyle(AppColor.text)
                    if let p = recorder.routeProgress {
                        Text("·").foregroundStyle(AppColor.muted)
                        Text("noch \(Self.km(p.leftM))")
                            .font(.app(15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(AppColor.blue)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(AppColor.surface.opacity(0.95), in: Capsule())
                .overlay(Capsule().stroke(AppColor.border, lineWidth: 1))
                .padding(.bottom, 60)
            }
    }

    // MARK: Grosse Karte — Übersicht wie Komoot, Werte kompakt darunter

    /// In niedrigen Fenstern (iPad: Fenster, geteilte Ansicht) scrollt der
    /// Bildschirm, statt die Steuerleiste abzuschneiden.
    private var expandedLayout: some View {
        ViewThatFits(in: .vertical) {
            expandedContent(mapHeight: nil)
            ScrollView { expandedContent(mapHeight: 160) }
        }
    }

    private func expandedContent(mapHeight: CGFloat?) -> some View {
        VStack(spacing: 0) {
            liveMap
                .frame(minHeight: mapHeight ?? 160, idealHeight: mapHeight ?? 160,
                       maxHeight: mapHeight ?? .infinity)
                .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
                .padding(.horizontal, AppSpacing.screen)
                .padding(.top, 8)

            VStack(spacing: AppSpacing.stack) {
                HStack {
                    Label(recorder.activity.rawValue, systemImage: recorder.activity.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.muted)
                    Spacer()
                    sensorBadge
                }
                .padding(.top, AppSpacing.stack)

                HStack(alignment: .firstTextBaseline) {
                    Text(recorder.durationString)
                        .font(.app(34, weight: .heavy).monospacedDigit())
                        .foregroundStyle(AppColor.text)
                    Spacer()
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "heart.fill")
                            .font(.app(15))
                            .foregroundStyle(recorder.currentHR != nil ? AppColor.red : AppColor.muted)
                        Text(recorder.currentHR.map { "\($0)" } ?? "–")
                            .font(.app(28, weight: .black).monospacedDigit())
                            .foregroundStyle(recorder.currentHR != nil ? AppColor.red : AppColor.muted)
                        Text("bpm")
                            .font(.footnote)
                            .foregroundStyle(AppColor.muted)
                    }
                }

                HStack(spacing: 0) {
                    liveStat("Distanz", recorder.distanceString)
                    liveStat(recorder.activity.isCycling ? "Tempo" : "Pace", recorder.paceString)
                    liveStat("Höhenmeter", "\(Int(recorder.elevationGain)) m")
                }

                routeGuidance

                controlRow
                    .padding(.bottom, AppSpacing.bottomInset)
            }
            .padding(.horizontal, AppSpacing.screen)
        }
    }

    // MARK: Kompakt — kleines Kartenfenster, grosse Werte (Joggen/Kraft)

    /// Passt die volle Höhe nicht (iPad: Fenster, geteilte Ansicht), wird
    /// zuerst die Karte kleiner; reicht auch das nicht, scrollt der
    /// Bildschirm — die Steuerleiste bleibt so immer erreichbar.
    private var compactLayout: some View {
        ViewThatFits(in: .vertical) {
            compactContent(mapHeight: 280)
            compactContent(mapHeight: 140)
            ScrollView { compactContent(mapHeight: 140) }
        }
    }

    private func compactContent(mapHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            // Live-Karte (nur Outdoor)
            if recorder.activity.usesGPS {
                liveMap
                    .frame(height: mapHeight)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
                    .padding(.horizontal, AppSpacing.screen)
                    .padding(.top, 16)
            }

            VStack(spacing: 20) {
                HStack {
                    Label(recorder.activity.rawValue, systemImage: recorder.activity.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.muted)
                    Spacer()
                    sensorBadge
                }
                .padding(.top, 16)

                Spacer(minLength: 4)

                Text(recorder.durationString)
                    .font(.app(recorder.activity.usesGPS ? 44 : 56,
                                  weight: .heavy).monospacedDigit())
                    .foregroundStyle(AppColor.text)

                // Rot nur, wenn echte Pulswerte fliessen — der Platzhalter
                // ohne Gurt ist ein legitimer Zustand, kein Alarm (Gute Form)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "heart.fill")
                        .font(.app(22))
                        .foregroundStyle(recorder.currentHR != nil ? AppColor.red : AppColor.muted)
                    Text(recorder.currentHR.map { "\($0)" } ?? "–")
                        .font(.app(recorder.activity.usesGPS ? 56 : 88,
                                      weight: .black).monospacedDigit())
                        .foregroundStyle(recorder.currentHR != nil ? AppColor.red : AppColor.muted)
                    Text("bpm")
                        .font(.title2)
                        .foregroundStyle(AppColor.muted)
                }

                if recorder.activity.usesGPS {
                    HStack(spacing: 0) {
                        liveStat("Distanz", recorder.distanceString)
                        liveStat(recorder.activity.isCycling ? "Tempo" : "Pace", recorder.paceString)
                        liveStat("Höhenmeter", "\(Int(recorder.elevationGain)) m")
                    }
                    routeGuidance
                } else {
                    HStack(spacing: 20) {
                        statMini("Ø", recorder.avgHR)
                        statMini("Max", recorder.maxHR)
                    }
                }

                Spacer(minLength: 4)

                controlRow
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, AppSpacing.screen)
        }
    }

    /// Steuerleiste der Live-Aufzeichnung: Foto, Pause/Weiter, Beenden.
    /// Die Kamera ist bewusst hier — so lässt sich unterwegs (oder in der
    /// Pause) ein Foto aufnehmen, das am Ende zur Einheit gespeichert wird.
    private var controlRow: some View {
        HStack(spacing: AppSpacing.stack) {
            Button {
                openCamera()
            } label: {
                Image(systemName: photo == nil ? "camera" : "camera.fill")
                    .font(.app(17, weight: .semibold))
                    .foregroundStyle(photo == nil ? AppColor.text : AppColor.primary)
                    .frame(width: 52, height: 52)
                    .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
                    .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                        .stroke(photo == nil ? AppColor.border : AppColor.primary, lineWidth: 1))
            }
            .accessibilityLabel(photo == nil ? "Foto aufnehmen" : "Neues Foto aufnehmen")
            .accessibilityHint(photo == nil ? "" : "Ersetzt das bereits aufgenommene Foto")

            // Füllt seinen Platz wie „Beenden" (gleiche Breite, gleiche Höhe 50),
            // statt mittig darin zu schweben
            Button {
                recorder.phase == .paused ? recorder.resume() : recorder.pause()
            } label: {
                Text(recorder.phase == .paused ? "Weiter" : "Pause")
                    .frame(maxWidth: .infinity, minHeight: 26)
            }
            .buttonStyle(OutlineButtonStyle())

            Button("Beenden") { confirmStop = true }
                .buttonStyle(PrimaryButtonStyle(fill: AppColor.red))
        }
    }

    private var liveMap: some View {
        Map(position: $liveCamera) {
            // Tour-Route (T3/5.2): gelaufener Teil grau, Rest blau gestrichelt —
            // klar unterscheidbar von der eigenen (orangen) Spur
            if let p = recorder.routeProgress, recorder.routeLine.count >= 2 {
                if p.index > 0 {
                    MapPolyline(coordinates: Array(recorder.routeLine[0...p.index]))
                        .stroke(AppColor.muted.opacity(0.7), lineWidth: 3)
                }
                if p.index < recorder.routeLine.count - 1 {
                    MapPolyline(coordinates: Array(recorder.routeLine[p.index...]))
                        .stroke(AppColor.blue.opacity(0.85),
                                style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                }
            } else {
                ForEach(recorder.routeSegments.indices, id: \.self) { i in
                    MapPolyline(coordinates: recorder.routeSegments[i])
                        .stroke(AppColor.blue.opacity(0.85),
                                style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                }
            }
            // Start-/Ziel-Marker der Route (Rundtour: ein gemeinsamer Punkt)
            if let start = recorder.routeSegments.first?.first {
                Annotation(routeEndsMeet ? "Start/Ziel" : "Start", coordinate: start) {
                    routeFlag
                }
            }
            if !routeEndsMeet, let end = recorder.routeSegments.last?.last {
                Annotation("Ziel", coordinate: end) {
                    routeFlag
                }
            }
            if displayCoordinates.count >= 2 {
                MapPolyline(coordinates: displayCoordinates)
                    .stroke(AppColor.track, lineWidth: 4)
            }
            if let pos = bestPosition {
                Annotation("", coordinate: pos) {
                    positionMarker
                }
            }
        }
        .mapStyle(.standard)
        // Manuelles Verschieben beendet die Verfolgung …
        .onMapCameraChange(frequency: .onEnd) { context in
            cameraHeading = context.camera.heading
            if context.camera.distance > 0 { followDistance = context.camera.distance }
            if !programmaticMove { followUser = false }
        }
        // … neue Positionen zentrieren die Kamera, solange sie folgt
        .onChange(of: recorder.locationTick) { _, _ in
            guard followUser, let pos = bestPosition else { return }
            recenter(on: pos, animated: false)
        }
        // … und die Karte dreht mit der Blickrichtung (Laufrichtung-oben)
        .onChange(of: recorder.headingDegrees) { _, _ in
            guard followUser, let pos = bestPosition else { return }
            recenter(on: pos, animated: false)
        }
        // Nächster Abbiegehinweis (5.3) — weicht dem Ankunfts-Banner
        .overlay(alignment: .top) {
            if !showArrival, let hint = recorder.nextHint, recorder.nextHintDistance <= 400 {
                HStack(spacing: 12) {
                    Image(systemName: hint.symbol)
                        .font(.app(22, weight: .bold))
                        .foregroundStyle(AppColor.white)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recorder.nextHintDistance <= 15
                             ? "Jetzt \(hint.phrase)"
                             : "In \(Self.hintMeters(recorder.nextHintDistance)) \(hint.phrase)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppColor.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AppColor.primary.opacity(0.96), in: RoundedRectangle(cornerRadius: AppRadius.control))
                .padding(10)
                .padding(.trailing, 48)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityLabel("Abbiegehinweis: in \(Int(recorder.nextHintDistance)) Metern \(hint.phrase)")
            }
        }
        // Sprachhinweise ein/aus (5.3) — nur wenn die Route Hinweise hat
        .overlay(alignment: .topLeading) {
            if voiceToggleVisible {
                Button {
                    voiceEnabled.toggle()
                    RouteVoice.shared.isEnabled = voiceEnabled
                    if voiceEnabled {
                        RouteVoice.shared.speak("Sprachhinweise ein")
                    } else {
                        RouteVoice.shared.stop()
                    }
                } label: {
                    Image(systemName: voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash")
                        .font(.app(15, weight: .semibold))
                        .foregroundStyle(voiceEnabled ? AppColor.primary : AppColor.muted)
                        .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                        .background(AppColor.surface, in: Circle())
                        .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
                }
                .padding(10)
                .padding(.top, recorder.nextHint != nil && recorder.nextHintDistance <= 400 || showArrival ? 50 : 0)
                .accessibilityLabel(voiceEnabled ? "Sprachhinweise ausschalten" : "Sprachhinweise einschalten")
            }
        }
        // Ziel erreicht (5.2)
        .overlay(alignment: .top) {
            if showArrival {
                HStack(spacing: 10) {
                    Image(systemName: "flag.checkered")
                        .font(.app(15, weight: .semibold))
                        .foregroundStyle(AppColor.primary)
                    Text("Ziel erreicht")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.text)
                    Spacer(minLength: 4)
                    Button("Beenden") { confirmStop = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.cta)
                    Button { showArrival = false } label: {
                        Image(systemName: "xmark")
                            .font(.app(12, weight: .semibold))
                            .foregroundStyle(AppColor.muted)
                    }
                    .accessibilityLabel("Hinweis ausblenden")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(AppColor.surface.opacity(0.96), in: RoundedRectangle(cornerRadius: AppRadius.control))
                .overlay(RoundedRectangle(cornerRadius: AppRadius.control).stroke(AppColor.border, lineWidth: 1))
                .padding(10)
                .padding(.trailing, 48)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        // Rückweg-Pfeil (5.2): Richtung und Abstand zur nächsten Routenstelle
        .overlay(alignment: .bottomLeading) {
            if recorder.isOffRoute, let target = recorder.nearestRoutePoint, let pos = bestPosition {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up")
                        .font(.app(15, weight: .bold))
                        .foregroundStyle(AppColor.white)
                        .rotationEffect(.degrees(Self.bearing(from: pos, to: target) - cameraHeading))
                        .animation(.easeOut(duration: 0.3), value: cameraHeading)
                    Text("\(Int(recorder.offRouteDistance)) m zur Route")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppColor.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(AppColor.red, in: Capsule())
                .padding(10)
                .accessibilityLabel("Zurück zur Route: \(Int(recorder.offRouteDistance)) Meter")
            }
        }
        // Vollbild optional ein-/ausschalten
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { mapFullscreen.toggle() }
            } label: {
                Image(systemName: mapFullscreen
                      ? "arrow.down.right.and.arrow.up.left"
                      : "arrow.up.left.and.arrow.down.right")
                    .font(.app(15, weight: .semibold))
                    .foregroundStyle(AppColor.muted)
                    .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                    .background(AppColor.surface, in: Circle())
                    .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
            }
            .padding(10)
            .accessibilityLabel(mapFullscreen ? "Karte verkleinern" : "Karte auf Vollbild")
        }
        // Zentrier-Button: zurück zur eigenen Position (Fallback: Routenstart)
        .overlay(alignment: .bottomTrailing) {
            Button {
                followUser = true
                if let pos = bestPosition ?? recorder.routeSegments.first?.first {
                    recenter(on: pos, animated: true)
                }
            } label: {
                Image(systemName: followUser ? "location.fill" : "location")
                    .font(.app(15, weight: .semibold))
                    .foregroundStyle(followUser ? AppColor.primary : AppColor.muted)
                    .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                    .background(AppColor.surface, in: Circle())
                    .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
            }
            .padding(10)
            .accessibilityLabel("Karte auf meine Position zentrieren")
            .accessibilityValue(followUser ? "Karte folgt der Position" : "")
        }
    }

    /// Positionsmarker nach Mockup (2026-08-25): mintgrüner Punkt (GPS-Farbe)
    /// mit weichem Halo; die Richtung zeigt ein weisser Pfeil, der aussen um
    /// den Punkt kreist — um die Kartendrehung korrigiert und sanft animiert.
    private var positionMarker: some View {
        ZStack {
            Circle().fill(RadialGradient(
                colors: [AppColor.white.opacity(0.20), AppColor.white.opacity(0)],
                center: .center, startRadius: 10, endRadius: 38))
                .frame(width: 76, height: 76)
            if let heading = recorder.headingDegrees {
                HeadingArrow()
                    .fill(AppColor.text)
                    .overlay(HeadingArrow()
                        .stroke(AppColor.text,
                                style: StrokeStyle(lineWidth: 5, lineJoin: .round)))
                    .frame(width: 17, height: 19)
                    .shadow(color: AppColor.black.opacity(0.3), radius: 1.5, y: 1)
                    .offset(y: -27)
                    .rotationEffect(.degrees(heading - cameraHeading))
                    .animation(.easeOut(duration: 0.25),
                               value: recorder.headingDegrees)
            }
            Circle().fill(AppColor.green).frame(width: 20, height: 20)
                .overlay(Circle().stroke(AppColor.white, lineWidth: 4))
        }
    }

    /// Beste bekannte Position: aufgezeichneter Track vor roher Position.
    private var bestPosition: CLLocationCoordinate2D? {
        recorder.trackCoordinates.last ?? recorder.lastKnownCoordinate
    }

    /// Start und Ziel der Route liegen (fast) aufeinander → Rundtour.
    private var routeEndsMeet: Bool {
        guard let a = recorder.routeSegments.first?.first,
              let b = recorder.routeSegments.last?.last else { return true }
        return CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude)) < 50
    }

    private var routeFlag: some View {
        Image(systemName: "flag.fill")
            .font(.app(12, weight: .semibold))
            .foregroundStyle(AppColor.white)
            .frame(width: 24, height: 24)
            .background(AppColor.blue, in: Circle())
            .overlay(Circle().stroke(AppColor.white, lineWidth: 1.5))
    }

    /// Kamera auf eine Koordinate setzen — Laufrichtung-oben (course-up),
    /// im zuletzt gewählten Zoom. Ohne Kompasswert bleibt die aktuelle Drehung.
    private func recenter(on coord: CLLocationCoordinate2D, animated: Bool) {
        programmaticMove = true
        let heading = recorder.headingDegrees ?? cameraHeading
        // Mit Route und bekannter Richtung liegt der Mittelpunkt etwas voraus
        // (Position im unteren Drittel) — man sieht, was kommt
        var center = coord
        if recorder.routeProgress != nil, recorder.headingDegrees != nil {
            let ahead = followDistance * 0.18   // Meter voraus, zoomabhängig
            let rad = heading * .pi / 180
            center = CLLocationCoordinate2D(
                latitude: coord.latitude + ahead * cos(rad) / 111_320,
                longitude: coord.longitude + ahead * sin(rad) / (111_320 * cos(coord.latitude * .pi / 180)))
        }
        let camera = MapCamera(centerCoordinate: center, distance: followDistance,
                               heading: heading, pitch: 0)
        withAnimation(.easeOut(duration: animated ? 0.4 : 0.3)) {
            liveCamera = .camera(camera)
        }
        // Pfeil-Korrektur sofort aktuell halten (nicht erst beim nächsten
        // Kamera-Ereignis) — der Marker zeigt beim Folgen konstant nach oben
        cameraHeading = heading
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { programmaticMove = false }
    }

    /// Optionales Foto zur Einheit — erscheint später in der Galerie.
    private var photoPicker: some View {
        VStack(spacing: AppSpacing.stack) {
            if let photo {
                ZStack(alignment: .topTrailing) {
                    // Vorschau im späteren Reel-Zuschnitt (9:16), damit
                    // sichtbar ist, was in der Galerie erscheint
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 124, height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
                    Button {
                        self.photo = nil
                        photoItem = nil
                        WorkoutPhotoService.clearActivePhoto(recordingId: recorder.recordingId)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.app(12, weight: .bold))
                            .foregroundStyle(AppColor.white)
                            .frame(width: 28, height: 28)
                            .background(AppColor.black.opacity(0.5), in: Circle())
                    }
                    .padding(8)
                    .accessibilityLabel("Foto entfernen")
                }
                .frame(maxWidth: .infinity, alignment: .center)
            } else {
                HStack(spacing: AppSpacing.stack) {
                    Button {
                        openCamera()
                    } label: {
                        Label("Foto aufnehmen", systemImage: "camera")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(AppColor.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
                            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                                .stroke(AppColor.border, lineWidth: 1))
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Auswählen", systemImage: "photo")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(AppColor.text)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
                            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                                .stroke(AppColor.border, lineWidth: 1))
                    }
                }
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    attachPhoto(image)
                }
            }
        }
        .fullScreenCover(isPresented: $showRouteFullscreen) {
            RouteFullscreenView(plannedSegments: recorder.routeSegments,
                                coordinates: displayCoordinates)
        }
    }

    /// Routenführung (5.2): Rest, Resthöhenmeter, Ankunft — und das
    /// Höhenprofil mit der eigenen Position, sobald die Route Höhen hat.
    @ViewBuilder
    private var routeGuidance: some View {
        if let p = recorder.routeProgress {
            VStack(spacing: 8) {
                HStack(spacing: 0) {
                    liveStat(p.nextWaypointM != nil ? "Noch · nächster Punkt" : "Noch bis Ziel",
                             p.nextWaypointM.map { "\(Self.km(p.leftM)) · \(Self.km($0))" } ?? Self.km(p.leftM))
                    liveStat("Hm noch", ElevationProfileView.hasProfile(recorder.routeElevations)
                             ? "↑\(Int(p.ascentLeftM)) ↓\(Int(p.descentLeftM))" : "–")
                    liveStat("Ankunft ca.", p.etaMinutes.map { Self.clock(inMinutes: $0) } ?? "–")
                }
                if ElevationProfileView.hasProfile(recorder.routeElevations) {
                    ElevationProfileView(segments: recorder.routeSegments,
                                         elevations: recorder.routeElevations,
                                         compact: true, progressKm: p.doneM / 1000)
                        .frame(height: 36)
                        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.control))
                }
            }
        }
    }

    /// Nur zeigen, wenn die Route überhaupt Hinweise hat (Demo: Luftlinie ohne Knick → keine).
    private var voiceToggleVisible: Bool { recorder.hasHints }

    /// Abstand für das Banner: auf 10 m gerundet, ab 1 km in Kilometern.
    private static func hintMeters(_ meters: Double) -> String {
        meters >= 1000 ? String(format: "%.1f km", meters / 1000) : "\(max(10, Int(meters / 10) * 10)) m"
    }

    private static func km(_ meters: Double) -> String {
        meters < 1000 ? "\(Int(meters.rounded())) m" : String(format: "%.1f km", meters / 1000)
    }

    private static func clock(inMinutes minutes: Int) -> String {
        let date = Date().addingTimeInterval(TimeInterval(minutes * 60))
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// Kurs von a nach b in Grad (0 = Nord).
    private static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    private func liveStat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.app(22, weight: .bold).monospacedDigit())
                .foregroundStyle(AppColor.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(AppColor.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private var sensorBadge: some View {
        let hr = recorder.hrState
        let gps = recorder.gpsState
        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(hr.isConnected ? AppColor.green : AppColor.muted)
                    .frame(width: 8, height: 8)
                Text("Gurt").font(.caption).foregroundStyle(AppColor.muted)
            }
            if recorder.activity.usesGPS {
                HStack(spacing: 6) {
                    Circle()
                        .fill(gps.isActive ? AppColor.green : AppColor.orange)
                        .frame(width: 8, height: 8)
                    Text("GPS").font(.caption).foregroundStyle(AppColor.muted)
                }
            }
        }
    }

    private func statMini(_ label: String, _ value: Int?) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(AppColor.muted)
            Text(value.map { "\($0)" } ?? "–")
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(AppColor.text)
        }
    }

    // MARK: Zusammenfassung

    private var summary: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.stack) {
                HStack {
                    Label(recorder.activity.rawValue, systemImage: recorder.activity.icon)
                        .font(.headline)
                        .foregroundStyle(AppColor.text)
                    Spacer()
                    Text(recorder.durationString)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(AppColor.muted)
                }
                .padding(.top, 24)

                // Route (nur Outdoor mit Track); Tour-Route als gedeckte Linie dahinter
                if recorder.activity.usesGPS, displayCoordinates.count >= 2 {
                    // Inline statisch (Kartengesten vs. Scrollen) — Tipp
                    // oder Vollbild-Knopf öffnet die zoombare Ansicht
                    ZStack(alignment: .topTrailing) {
                        Map {
                            ForEach(recorder.routeSegments.indices, id: \.self) { i in
                                MapPolyline(coordinates: recorder.routeSegments[i])
                                    .stroke(AppColor.blue.opacity(0.85),
                                            style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                            }
                            MapPolyline(coordinates: displayCoordinates)
                                .stroke(AppColor.track, lineWidth: 4)
                        }
                        .allowsHitTesting(false)

                        Button {
                            showRouteFullscreen = true
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.app(15, weight: .semibold))
                                .foregroundStyle(AppColor.muted)
                                .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                                .background(AppColor.surface, in: Circle())
                                .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
                        }
                        .padding(10)
                        .accessibilityLabel("Route im Vollbild ansehen")
                    }
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: AppRadius.card))
                    .contentShape(RoundedRectangle(cornerRadius: AppRadius.card))
                    .onTapGesture { showRouteFullscreen = true }
                }

                // Statistiken
                if recorder.activity.usesGPS {
                    HStack(spacing: AppSpacing.stack) {
                        summaryStat("Distanz",
                                    recorder.distanceMeters >= 1000
                                        ? String(format: "%.2f", recorder.distanceMeters / 1000)
                                        : "\(Int(recorder.distanceMeters))",
                                    recorder.distanceMeters >= 1000 ? "km" : "m", AppColor.text)
                        summaryStat(recorder.activity.isCycling ? "Tempo" : "Pace",
                                    recorder.paceString, "", AppColor.text)
                        summaryStat("Höhenmeter", "\(Int(recorder.elevationGain))", "m", AppColor.text)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: AppSpacing.stack) {
                    summaryStat("Ø HF", recorder.avgHR.map { "\($0)" } ?? "–", "bpm", AppColor.primary)
                    summaryStat("Max HF", recorder.maxHR.map { "\($0)" } ?? "–", "bpm", AppColor.red)
                    summaryStat("Messwerte", "\(recorder.samples.count)", "", AppColor.muted)
                }
                .fixedSize(horizontal: false, vertical: true)

                // HF-Kurve (geteiltes Chart aus Analytics)
                if recorder.samples.count >= 2 {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Herzfrequenz-Verlauf (bpm)")
                            .font(.subheadline.bold())
                            .foregroundStyle(AppColor.text)
                        HrLineChart(chart: recorder.hrPoints)
                            .frame(height: 180)
                    }
                    .padding(AppSpacing.card)
                    .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
                }

                if let err = saveError {
                    InlineErrorBanner(message: err)
                }

                photoPicker

                Button(isSaving ? "Speichern…" : "Training speichern") { save() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isSaving)
                    .padding(.top, 8)

                Button("Verwerfen") { confirmDiscard = true }
                    .font(.subheadline)
                    .foregroundStyle(AppColor.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)

                if isDemo {
                    Text("Demo-Modus: Das Training wird nicht ans Backend übertragen.")
                        .font(.caption)
                        .foregroundStyle(AppColor.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, AppSpacing.screen)
            .padding(.bottom, AppSpacing.bottomInset)
            .contentColumn()
        }
        .alert("Training verwerfen?", isPresented: $confirmDiscard) {
            Button("Abbrechen", role: .cancel) {}
            Button("Verwerfen", role: .destructive) {
                WorkoutRecorder.clearSnapshot(recordingId: recorder.recordingId)
                WorkoutPhotoService.clearActivePhoto(recordingId: recorder.recordingId)
                complete()
            }
        } message: {
            Text("Die Aufzeichnung wird endgültig gelöscht.")
        }
    }

    private func summaryStat(_ label: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            // Einheit steht in allen Kacheln neben der Zahl, nie darunter
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.app(17, weight: .black).monospacedDigit())
                    .foregroundStyle(color)
                if !unit.isEmpty {
                    Text(unit).font(.caption).foregroundStyle(AppColor.muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(AppColor.muted)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
        .accessibilityElement(children: .combine)
    }

    /// Foto übernehmen: einmal zuschneiden (klein), als Vorschau halten und
    /// sofort persistieren. Spart Speicher (kein 12-MP-Original im RAM) und
    /// übersteht einen App-Kill während der Aufzeichnung.
    private func attachPhoto(_ image: UIImage) {
        guard let data = WorkoutPhotoService.prepare(image) else { photo = image; return }
        photo = UIImage(data: data) ?? image
        if let rid = recorder.recordingId {
            WorkoutPhotoService.saveActivePhotoData(data, recordingId: rid)
        }
    }

    // MARK: Speichern

    /// Verhindert doppelte Abschlüsse: Ein zweiter onDone() aus einem
    /// verspäteten Task würde eine bereits neu gestartete Aufzeichnung löschen.
    @State private var finished = false

    private func complete() {
        guard !finished else { return }
        finished = true
        onDone()
    }

    private func save() {
        guard let started = recorder.startedAt, !isSaving, !finished else { return }
        let rid = recorder.recordingId
        if isDemo {
            WorkoutRecorder.clearSnapshot(recordingId: rid)
            WorkoutPhotoService.clearActivePhoto(recordingId: rid)
            complete()
            return
        }
        guard let clientId = auth.clientId, !clientId.isEmpty else {
            saveError = "Nicht angemeldet — bitte erneut anmelden. Das Training bleibt auf dem Gerät gesichert."
            return
        }
        isSaving = true
        saveError = nil
        var payload = WorkoutUploadService.Payload(
            clientId: clientId,
            trainingType: recorder.activity.rawValue,
            startedAt: started,
            duration: recorder.durationString,
            samples: recorder.samples,
            track: recorder.track.isEmpty ? nil : recorder.track,
            distanceMeters: recorder.distanceMeters > 0 ? recorder.distanceMeters : nil,
            elevationGain: recorder.elevationGain > 0 ? recorder.elevationGain : nil
        )
        payload.clientRecordingId = rid
        // Nur das Foto DIESER Aufzeichnung — nie eine Altlast
        let photoData: Data? = WorkoutPhotoService.activePhotoData(recordingId: rid)
            ?? photo.flatMap { WorkoutPhotoService.prepare($0) }

        /// Vorübergehender Fehler: Training UND Foto in die Warteschlange — das
        /// Backend dedupliziert über die Aufzeichnungs-ID, Nachreichen ist sicher.
        func enqueueAndFinish(_ message: String) async {
            var queued = payload
            if let photoData { queued.photoFile = WorkoutUploadService.shared.stashPhoto(photoData) }
            guard WorkoutUploadService.shared.queue(queued) else {
                // Nicht eingereiht: Snapshot bleibt, Wiederherstellung greift
                saveError = "Training konnte nicht zwischengespeichert werden — bitte erneut versuchen."
                isSaving = false
                return
            }
            WorkoutPhotoService.clearActivePhoto(recordingId: rid)
            WorkoutRecorder.clearSnapshot(recordingId: rid)
            saveError = message
            // isSaving bleibt gesetzt: kein zweiter Tipp im Wartefenster
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            complete()
        }

        Task {
            let reviewId: Int?
            do {
                reviewId = try await WorkoutUploadService.shared.upload(payload)
            } catch {
                switch WorkoutUploadService.classify(error) {
                case .transient:
                    await enqueueAndFinish(error is URLError
                        ? "Kein Netz — Training gespeichert und wird automatisch nachgereicht."
                        : "Server nicht erreichbar — Training gespeichert und wird automatisch nachgereicht.")
                case .sessionExpired:
                    await enqueueAndFinish("Sitzung abgelaufen — Training ist auf dem Gerät gesichert und wird nach dem erneuten Anmelden übertragen.")
                case .forbidden:
                    await enqueueAndFinish("Kein Zugriff auf dieses Konto — Training ist auf dem Gerät gesichert und wird nach dem erneuten Anmelden übertragen.")
                case .rejected(let reason):
                    // Erneutes Senden hilft nicht: nicht still einreihen.
                    // Der Snapshot bleibt, bis gespeichert oder verworfen wird.
                    saveError = "Training wurde nicht angenommen: \(reason). Du kannst es erneut versuchen oder verwerfen."
                    isSaving = false
                }
                return
            }
            // Ohne id wäre das Foto nicht zuordenbar → wie vorübergehender
            // Fehler behandeln, die Dedupe-ID macht den erneuten Upload gefahrlos
            guard let reviewId else {
                await enqueueAndFinish("Training wird automatisch nachgereicht.")
                return
            }

            if let photoData, let image = UIImage(data: photoData) {
                do {
                    try await WorkoutPhotoService.shared.upload(
                        clientId: clientId, reviewId: reviewId, image: image)
                } catch {
                    let name = WorkoutUploadService.shared.stashPhoto(photoData)
                    WorkoutUploadService.shared.queuePhoto(
                        clientId: clientId, reviewId: reviewId, photoFile: name)
                }
            }
            WorkoutPhotoService.clearActivePhoto(recordingId: rid)
            WorkoutRecorder.clearSnapshot(recordingId: rid)
            complete()
        }
    }
}


// MARK: - HeadingArrow

/// Richtungspfeil des Positionsmarkers (Mockup 2026-08-25): Navigations-
/// Dart mit eingekerbter Unterkante; die runden Ecken entstehen über den
/// Round-Join-Stroke um die gefüllte Form.
struct HeadingArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))                            // Spitze
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))                         // rechts unten
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.height * 0.3))     // Kerbe
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))                         // links unten
        p.closeSubpath()
        return p
    }
}
