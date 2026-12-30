import SwiftUI
import UIKit

/// Hält Inhalt von den Fensterknöpfen frei, die iPadOS in Fenstern oben
/// links einblendet. Bildschirme mit Navigationsleiste brauchen das nicht —
/// dort ordnet das System die Knöpfe selbst ein. Bildschirme ohne Leiste
/// (Aufzeichnung, Zusammenfassung) würden sonst überdeckt.
///
/// Im Vollbild und auf dem iPhone ist der Zusatzabstand 0.
extension View {
    func windowControlsClearance() -> some View {
        modifier(WindowControlsClearance())
    }
}

private struct WindowControlsClearance: ViewModifier {
    @State private var extraTop: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.top, extraTop)
            .background {
                WindowControlsProbe(extraTop: $extraTop)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// Misst, wie viel der an Ecken angepasste Sicherheitsbereich oben über
/// den gewöhnlichen hinausgeht — das ist die Höhe der Fensterknöpfe.
private struct WindowControlsProbe: UIViewRepresentable {
    @Binding var extraTop: CGFloat

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.onChange = { value in
            if abs(extraTop - value) > 0.5 { extraTop = value }
        }
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        var onChange: ((CGFloat) -> Void)?
        /// Ab dieser seitlichen Einrückung gilt die Ecke als von
        /// Fensterknöpfen belegt (runde Bildschirmecken bleiben darunter).
        private static let controlsMinWidth: CGFloat = 40

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        private func report() {
            var extra: CGFloat = 0
            if #available(iOS 26.0, *) {
                // Auch runde Bildschirmecken verschieben den angepassten
                // Bereich um einige Punkte. Fensterknöpfe erkennt man daran,
                // dass sie seitlich deutlich mehr Platz belegen.
                let sideways = directionalEdgeInsets(for: .safeArea(cornerAdaptation: .horizontal))
                let plain = NSDirectionalEdgeInsets(top: safeAreaInsets.top, leading: effectiveUserInterfaceLayoutDirection == .rightToLeft ? safeAreaInsets.right : safeAreaInsets.left, bottom: 0, trailing: 0)
                if sideways.leading - plain.leading >= Self.controlsMinWidth {
                    let adapted = directionalEdgeInsets(for: .safeArea(cornerAdaptation: .vertical))
                    extra = max(0, adapted.top - plain.top)
                }
            }
            // Nicht mitten im Layout-Durchlauf in den SwiftUI-Zustand schreiben
            DispatchQueue.main.async { [onChange] in onChange?(extra) }
        }
    }
}
