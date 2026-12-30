import SwiftUI
import UIKit

/// App-Farben — Marken-Palette von sihltraining.ch
/// (Pythia-Analyse 2026-08: grünstichige Dunkelflächen, warmes Off-White,
/// Salbeigrau, Marken-Olive; Erdton-Orange EXKLUSIV für den einen
/// Haupt-CTA pro Screen, Messing für Belege/Wertigkeit).
enum AppColor {
    // Brand olive (≈ Website #606C38)
    static let primary      = Color(hex: 0x636B2F)
    static let primaryLight = Color(hex: 0x7A8438)
    static let primaryDark  = Color(hex: 0x4D5324)

    // Dark surfaces — grünstichiges Nahschwarz (vorher Blaustich)
    static let background   = Color(hex: 0x12140F)
    static let surface      = Color(hex: 0x1B2016)
    static let surface2     = Color(hex: 0x252C1E)

    // Text — warmes Off-White + Salbeigrau
    static let text         = Color(hex: 0xF5F3EE)
    static let muted        = Color(hex: 0x9AA38C)

    // Border
    static let border       = Color(hex: 0x363E2A)

    // Erdton-Orange — NUR für die eine dominante Aktion pro Screen
    static let cta          = Color(hex: 0xC8532B)
    /// Live-Track-/Routenlinien auf Karten. Bewusst dieselbe Signalfarbe wie
    /// `cta` — die Form (Linie vs. Button) disambiguiert; als eigenes Token,
    /// damit die Entscheidung dokumentiert und später änderbar ist.
    static let track        = cta
    // Mattes Messing — Belege/Wertigkeit (Abo-Badge, Zertifikate, Messwerte)
    static let brass        = Color(hex: 0xB89A56)

    // Semantic
    static let green        = Color(hex: 0x34D399)
    static let red          = Color(hex: 0xF87171)
    static let orange       = Color(hex: 0xFFAA33)
    static let blue         = Color(hex: 0x60A5FA)

    // Neutral
    static let white        = Color.white
    static let black        = Color.black

    // Herzfrequenz-Zonen (Training-Reviews, Chat-Datenkarten)
    static let zoneMax       = Color(hex: 0xC2234D)
    static let zoneIntense   = Color(hex: 0xD18B37)
    static let zoneModerate  = Color(hex: 0x839C4D)
    static let zoneLight     = Color(hex: 0x03A4B6)
    static let zoneVeryLight = Color(hex: 0x9E9E9E)

    /// Serienfarben für Vergleichsdiagramme — kategorial, bewusst ausserhalb
    /// der Marken-Palette: die Kurven müssen klar unterscheidbar bleiben.
    static let chartSeries: [Color] = [
        Color(hex: 0xEF5350),   // rot
        Color(hex: 0x42A5F5),   // blau
        Color(hex: 0x66BB6A),   // grün
        Color(hex: 0xFF7043),   // orange
        Color(hex: 0xAB47BC),   // lila
    ]
}

/// Abstands-Raster — Designsystem-Tokens statt Literale in den Views.
///
/// Regel (prüft `DesignGridTests`): Jeder Abstand ist gerade (2er-Raster für
/// das Innere von Bauteilen: 2, 4, 6, 8, 10, 12, 14), ab 16 gilt das
/// 4er-Raster (16, 20, 24, 32, 40, 48 …). 10 und 14 sind die Polster von
/// Chips und Zeilen laut `Brand/sihlmove-tokens.css`.
enum AppSpacing {
    /// Horizontales Screen-Randpadding aller Haupt-Screens
    static let screen: CGFloat = 20
    /// Standard-Innenpadding von Cards
    static let card: CGFloat = 16
    /// Innenpadding von Hero-/Summary-Cards
    static let hero: CGFloat = 20
    /// Vertikaler Abstand zwischen Cards/Sektionen einer Liste
    static let stack: CGFloat = 12
    /// Abstand am Listenende (vor der TabBar)
    static let bottomInset: CGFloat = 24
    /// Bottom-Offset für Toasts
    static let toastBottom: CGFloat = 32
    /// Mindestmass einer Tippfläche (Apple HIG)
    static let touch: CGFloat = 44
    /// Maximale Breite der Inhaltsspalte (inkl. Screen-Rand) — greift nur
    /// auf dem iPad, das iPhone ist schmaler
    static let contentMaxWidth: CGFloat = 720
}

extension View {
    /// Hält Scroll-Inhalte auf breiten Bildschirmen (iPad) in einer mittigen
    /// Spalte, statt Knöpfe und Karten über die volle Breite zu ziehen.
    /// Nach dem horizontalen Screen-Padding anwenden.
    func contentColumn() -> some View {
        frame(maxWidth: AppSpacing.contentMaxWidth)
            .frame(maxWidth: .infinity)
    }

    /// Vergrössert die Tippfläche auf mindestens 44 pt Höhe, ohne das
    /// Layout zu verschieben: `visibleHeight` ist die sichtbare Höhe des
    /// Elements, der Überstand wird per negativem Padding ausgeglichen.
    func touchTarget(visibleHeight: CGFloat) -> some View {
        let extra = max(0, (AppSpacing.touch - visibleHeight) / 2)
        return frame(minWidth: AppSpacing.touch, minHeight: AppSpacing.touch)
            .contentShape(Rectangle())
            .padding(.vertical, -extra)
    }
}

/// Eckenradien — zwei Arbeitsstufen plus Hero.
enum AppRadius {
    /// Cards & Container
    static let card: CGFloat = 14
    /// Buttons, Chips, Banner, kleine Controls
    static let control: CGFloat = 10
    /// Hero-Cards & Sheet-Flächen
    static let hero: CGFloat = 20
}

extension Color {
    /// Erzeugt eine Farbe aus einem 0xRRGGBB Integer (wie Flutter `Color(0xFF......)`).
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}


// MARK: - Schrift

/// Schriftskala des Designsystems (`Brand/sihlmove-tokens.css`). Sie deckt
/// sich mit den iOS-Textstilen caption (12), footnote (13), subheadline (15),
/// headline/body (17), title2 (22), title (28) und largeTitle (34). Nicht auf
/// der Skala und darum nicht verwendet: caption2 (11), callout (16),
/// title3 (20). `DesignGridTests` prüft beides.
enum AppType {
    /// Textgrössen: Badge, Caption, Chip, Body/Zeile, Headline, Titel, Titel XL, Kennzahl
    static let scale: [CGFloat] = [10, 12, 13, 15, 17, 22, 28, 34]
    /// Display-Grössen für Timer, Countdown und grosse Symbole
    static let display: [CGFloat] = [40, 48, 64, 90, 96]
}

extension Font {
    /// Systemschrift in fester Grundgrösse, die mit Dynamic Type mitskaliert —
    /// `Font.system(size:)` skaliert NICHT und schliesst Nutzer mit grosser
    /// Schrift aus. Die Grundgrösse gilt bei Standard-Textgrösse unverändert,
    /// darum ist die Umstellung layout-neutral.
    static func app(_ size: CGFloat,
                    weight: Font.Weight = .regular,
                    design: Font.Design = .default) -> Font {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
        return .system(size: scaled, weight: weight, design: design)
    }
}
