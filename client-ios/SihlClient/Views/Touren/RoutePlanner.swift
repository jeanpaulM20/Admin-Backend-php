import SwiftUI
import MapKit

// MARK: - RoutePinView

/// Pin auf der Karte: S = Start (Olive), Ziffer = Zwischenpunkt (Messing),
/// Z = Ziel (CTA-Orange); rot = abseits der Wege bzw. nicht erreichbar.
/// 26 pt Optik, 44 pt Trefffläche; beim Ziehen leicht vergrössert.
struct RoutePinView: View {
    let role: RoutePlannerModel.Role
    var flagged = false
    var lifted = false
    var label = ""

    private var color: Color {
        if flagged { return AppColor.red }
        switch role {
        case .start:       return AppColor.primary
        case .via:         return AppColor.brass
        case .destination: return AppColor.cta
        }
    }

    private var text: String {
        switch role {
        case .start:        return "S"
        case .via(let i):   return "\(i)"
        case .destination:  return "Z"
        }
    }

    var body: some View {
        Text(text)
            .font(.app(12, weight: .bold))
            .foregroundStyle(AppColor.white)
            .frame(width: 26, height: 26)
            .background(color, in: Circle())
            .overlay(Circle().stroke(AppColor.white, lineWidth: 2))
            .shadow(color: .black.opacity(lifted ? 0.45 : 0.25), radius: lifted ? 6 : 2, y: lifted ? 3 : 1)
            .scaleEffect(lifted ? 1.35 : 1)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .accessibilityLabel(flagged ? "\(label), abseits der Wege" : label)
            .accessibilityHint("Tippen für Aktionen, ziehen zum Verschieben")
    }
}

// MARK: - RoutePlannerPanel

/// Panel unter der Karte im Planungsmodus: Aktivität, Live-Kennzahlen,
/// Mini-Höhenprofil und die Aktionen. „Tour starten“ ist der eine CTA.
struct RoutePlannerPanel: View {
    let model: RoutePlannerModel
    let onLocate: () -> Void
    let onFit: () -> Void
    /// Speichern; `true` = ausdrücklich als neue Route (Kopie)
    let onSave: (Bool) -> Void
    let onDetails: (TourDetail) -> Void
    let onStart: (TourDetail) -> Void

    var body: some View {
        VStack(spacing: 10) {
            // Aktivität — gleiches Chip-Schema wie Rundtour/Discovery
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RoundtripActivity.allCases) { a in
                        chip(a)
                    }
                }
                .padding(.horizontal, AppSpacing.card)
            }
            .padding(.horizontal, -AppSpacing.card)

            status

            // Mini-Höhenprofil — Tipp öffnet die Details mit dem vollen Profil
            if let r = model.result, ElevationProfileView.hasProfile(r.elevations) {
                ElevationProfileView(segments: r.segments, elevations: r.elevations, compact: true)
                    .frame(height: AppSpacing.touch)
                    .background(AppColor.surface2, in: RoundedRectangle(cornerRadius: AppRadius.control))
                    .contentShape(Rectangle())
                    .onTapGesture { onDetails(r) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Öffnet die Details mit dem Höhenprofil")
            }

            HStack(spacing: 8) {
                iconButton("arrow.uturn.backward", "Letzten Punkt entfernen",
                           disabled: model.points.isEmpty) { model.removeLast() }
                iconButton("arrow.triangle.2.circlepath",
                           model.roundtrip ? "Rundkurs ausschalten" : "Rundkurs: zurück zum Start",
                           active: model.roundtrip) { model.setRoundtrip(!model.roundtrip) }
                // Lesezeichen: gefüllt = gespeichert und unverändert
                iconButton(model.isSaved ? "bookmark.fill" : "bookmark",
                           model.isSaved ? "Route ist gespeichert" : "Route speichern",
                           disabled: model.result == nil || model.isSaving || model.isSaved,
                           active: model.isSaved) { onSave(false) }
                moreMenu

                Spacer(minLength: 0)

                Button {
                    if let r = model.result { onStart(r) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill").font(.app(12, weight: .bold))
                        Text("Tour starten").font(.footnote.bold())
                    }
                    .lineLimit(1)
                    .foregroundStyle(AppColor.white)
                    .padding(.horizontal, 14)
                    .frame(height: AppSpacing.touch)
                    .background(AppColor.cta, in: RoundedRectangle(cornerRadius: AppRadius.control))
                    .fixedSize()
                }
                .disabled(model.result == nil)
                .opacity(model.result == nil ? 0.45 : 1)
            }
        }
        .padding(AppSpacing.card)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.card))
        .overlay(RoundedRectangle(cornerRadius: AppRadius.card).stroke(AppColor.border, lineWidth: 1))
        .padding(.horizontal, AppSpacing.screen)
        .padding(.bottom, 16)
    }

    // MARK: Status / Kennzahlen

    @ViewBuilder
    private var status: some View {
        if model.isCalculating {
            HStack(spacing: 10) {
                ProgressView().tint(AppColor.primary)
                Text("Route wird berechnet…")
                    .font(.footnote)
                    .foregroundStyle(AppColor.muted)
                Spacer()
            }
            .frame(minHeight: 44)
        } else if let error = model.error {
            VStack(spacing: 8) {
                InlineErrorBanner(message: error)
                if model.canRetry {
                    Button { model.retry() } label: {
                        Text("Nochmals versuchen")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(AppColor.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .touchTarget(visibleHeight: 18)
                    }
                }
            }
        } else if let r = model.result {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    stat("Distanz", r.distanceKm.map { TourFormat.distance($0) } ?? "–")
                    if let gain = r.elevationGain {
                        stat("Höhenmeter", r.elevationLoss.map { "↑\(gain) ↓\($0) m" } ?? "↑\(gain) m")
                    } else {
                        stat("Höhenmeter", "–")
                    }
                    stat("Dauer ca.", r.durationMin.map { TourFormat.duration($0) } ?? "–")
                    stat("Schwierigkeit", r.difficulty ?? "–")
                }
                if let note = r.description, r.elevationGain == nil {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(AppColor.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let warning = model.warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(AppColor.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { onDetails(r) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Öffnet die Details der Route")
        } else {
            // Der Bedienhinweis steht in der Kopfzeile — hier nur das Prinzip
            Text("Start, Zwischenpunkte, Ziel — die Route wird automatisch berechnet. Pins lassen sich ziehen.")
                .font(.footnote)
                .foregroundStyle(AppColor.muted)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
    }

    /// Seltenere Aktionen: Richtung umkehren, Route einpassen, Details, alles löschen.
    private var moreMenu: some View {
        Menu {
            Button(action: onLocate) {
                Label("Mein Standort als Start", systemImage: "location")
            }
            Button { model.reverse() } label: {
                Label("Richtung umkehren", systemImage: "arrow.left.arrow.right")
            }
            .disabled(model.points.count < 2)
            Button(action: onFit) {
                Label("Ganze Route zeigen", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .disabled(model.points.count < 2)
            Button {
                if let r = model.result { onDetails(r) }
            } label: {
                Label("Details und Höhenprofil", systemImage: "chart.xyaxis.line")
            }
            .disabled(model.result == nil)
            if model.savedRoute != nil {
                Button { onSave(true) } label: {
                    Label("Als neue Route speichern", systemImage: "bookmark")
                }
                .disabled(model.result == nil || model.isSaving)
            }
            Divider()
            Button(role: .destructive) { model.clear() } label: {
                Label("Alle Punkte löschen", systemImage: "trash")
            }
            .disabled(model.points.isEmpty)
        } label: {
            Image(systemName: "ellipsis")
                .font(.app(15, weight: .semibold))
                .foregroundStyle(AppColor.text)
                .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                .background(AppColor.surface2, in: RoundedRectangle(cornerRadius: AppRadius.control))
                .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                    .stroke(AppColor.border, lineWidth: 1))
        }
        .accessibilityLabel("Weitere Aktionen")
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.app(13, weight: .bold))
                .foregroundStyle(AppColor.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.app(10))
                .foregroundStyle(AppColor.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(AppColor.surface2, in: RoundedRectangle(cornerRadius: AppRadius.control))
    }

    private func chip(_ a: RoundtripActivity) -> some View {
        let selected = model.activity == a
        return Button { model.setActivity(a) } label: {
            HStack(spacing: 6) {
                Image(systemName: a.icon).font(.app(13))
                Text(a.label).font(.footnote.weight(selected ? .bold : .medium))
            }
            .foregroundStyle(selected ? AppColor.white : AppColor.muted)
            .padding(.horizontal, 12)
            .frame(height: AppSpacing.touch)
            .background(selected ? AppColor.primary : AppColor.surface2,
                        in: RoundedRectangle(cornerRadius: AppRadius.control))
            .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                .stroke(selected ? AppColor.primary : AppColor.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func iconButton(_ symbol: String, _ label: String, disabled: Bool = false,
                            active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.app(15, weight: .semibold))
                .foregroundStyle(active ? AppColor.white
                                 : disabled ? AppColor.muted.opacity(0.5) : AppColor.text)
                .frame(width: AppSpacing.touch, height: AppSpacing.touch)
                .background(active ? AppColor.primary : AppColor.surface2,
                            in: RoundedRectangle(cornerRadius: AppRadius.control))
                .overlay(RoundedRectangle(cornerRadius: AppRadius.control)
                    .stroke(active ? AppColor.primary : AppColor.border, lineWidth: 1))
        }
        .disabled(disabled)
        .accessibilityLabel(label)
    }
}
