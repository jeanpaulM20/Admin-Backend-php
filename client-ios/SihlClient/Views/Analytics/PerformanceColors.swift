import SwiftUI

// Farben zu den Leistungsdaten. Die Modelle liefern nur die Bedeutung
// (Fortschritt, Belastungsstufe) — die Farbe gehört in die Oberfläche.

extension PerformanceItem {
    /// Fortschritt grün, Rückschritt rot — in Liste und Detail gleich.
    var changeColor: Color {
        guard let improved = isImprovement else { return AppColor.muted }
        return improved ? AppColor.green : AppColor.red
    }
}

extension TrainingReview {
    /// Farbe der Trainingsbelastung, gleiche Stufen wie `trimpRating`.
    static func trimpColor(_ t: Double) -> Color {
        if t < 50  { return Color(hex: 0x4CAF50) }
        if t < 100 { return Color(hex: 0x8BC34A) }
        if t < 150 { return Color(hex: 0xFFC107) }
        if t < 200 { return Color(hex: 0xFF9800) }
        if t < 300 { return Color(hex: 0xFF5722) }
        return Color(hex: 0xF44336)
    }
}
