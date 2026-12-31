import Foundation
import SwiftUI

// MARK: - MetricHistoryPoint

/// Pendant zu `MetricHistoryPoint` in `models/metric_history.dart`.
/// Failable wie Flutters Parsing: Punkte mit unlesbarem Datum oder Wert
/// werden übersprungen statt auf "heute"/0 zu fallen.
struct MetricHistoryPoint {
    let date:  Date
    let value: Double
    let unit:  String

    init?(json: [String: Any]) {
        // Nur endliche Werte — "NaN"/"inf" würden die Chart-Achse sprengen
        guard let d = APIDate.parse("\(json["date"] ?? "")"),
              let v = Double("\(json["value"] ?? "")"), v.isFinite else { return nil }
        self.date  = d
        self.value = v
        self.unit  = json["unit"] as? String ?? ""
    }
}

// MARK: - PerformanceItem

/// Pendant zu `PerformanceItem` in `models/performance_section.dart`.
struct PerformanceItem: Hashable {
    let name:          String
    let value:         String
    let previousValue: String
    let change:        String
    let unit:          String
    let history:       [MetricHistoryPoint]

    init(json: [String: Any]) {
        self.name          = "\(json["key"]           ?? json["name"]          ?? "")"
        self.value         = "\(json["value"]         ?? "")"
        self.previousValue = "\(json["previousValue"] ?? "")"
        self.change        = "\(json["change"]        ?? "")"
        self.unit          = "\(json["unit"]          ?? "")"

        // Wie Flutter: unparsebare Punkte überspringen, 0-Werte behalten.
        self.history = (json["history"] as? [[String: Any]] ?? [])
            .compactMap { MetricHistoryPoint(json: $0) }
    }

    // Hashable: nach Name identifiziert
    static func == (l: Self, r: Self) -> Bool { l.name == r.name }
    func hash(into hasher: inout Hasher) { hasher.combine(name) }

    enum ChangeDirection { case up, down }

    /// Richtung der Veränderung, `nil` wenn sie sich nicht ablesen lässt.
    var changeDirection: ChangeDirection? {
        let c = change.lowercased()
        if c == "up" || c == "increase" || c.hasPrefix("+") { return .up }
        if c == "down" || c == "decrease" || c.hasPrefix("-") { return .down }
        return nil
    }

    /// Bei diesen Metriken ist ein Rückgang ein Fortschritt (Ziel: weniger).
    var lowerIsBetter: Bool {
        let n = name.lowercased()
        return ["gewicht", "fett", "bmi", "puls", "umfang", "taille"].contains { n.contains($0) }
    }

    /// Farbe codiert die Bedeutung (Fortschritt grün, Rückschritt rot),
    /// nicht das Vorzeichen — in Liste und Detail gleich.
    var changeColor: Color {
        guard let direction = changeDirection else { return AppColor.muted }
        return (direction == .down) == lowerIsBetter ? AppColor.green : AppColor.red
    }
}

// MARK: - PerformanceSection

/// Pendant zu `PerformanceSection` in `models/performance_section.dart`.
struct PerformanceSection: Identifiable {
    /// Stabil über Refreshes (Titel) — sonst klappen alle Sektionen zu.
    /// Doppelte Titel macht `AnalyticsViewModel` eindeutig.
    var id: String
    let title: String
    let items: [PerformanceItem]

    init(json: [String: Any]) {
        self.title = "\(json["section"] ?? json["title"] ?? "")"
        self.id = title.isEmpty ? "section" : title
        if let raw = json["data"] as? [[String: Any]] {
            self.items = raw.map { PerformanceItem(json: $0) }
        } else {
            self.items = []
        }
    }
}

// MARK: - HrPoint

/// Pendant zu `HrPoint` in `models/training_review.dart`.
struct HrPoint {
    let time:  String?
    let value: Double
}

// MARK: - TrainingReview

/// Pendant zu `TrainingReview` in `models/training_review.dart`.
struct TrainingReview: Identifiable, Hashable {
    let id:           String
    let date:         Date
    /// Datum lesbar? Unlesbare Einträge verwirft `PerformanceService`
    /// (statt sie als „heute" einzusortieren).
    let hasValidDate: Bool
    let trainingType: String
    let duration:     String?
    let hrMax:        Int?
    let hrAvg:        Int?
    let hrr:          Int?
    let hrv:          Double?
    /// Distanz in Metern (App-Aufzeichnungen mit GPS)
    let distance:      Double?
    let elevationGain: Int?
    let chart:        [HrPoint]

    init(json: [String: Any]) {
        let rawDate       = json["date"] as? String ?? ""
        // Ohne Server-ID eine stabile Ersatz-ID aus Datum + Typ
        self.id           = "\(json["id"] ?? "review-\(rawDate)-\(json["trainingType"] ?? "")")"
        let parsed        = APIDate.parse(rawDate)
        self.hasValidDate = parsed != nil
        self.date         = parsed ?? .distantPast
        self.trainingType = json["trainingType"] as? String ?? ""
        self.duration     = json["duration"] as? String
        self.hrMax        = Int("\(json["hrMax"] ?? "")")
        self.hrAvg        = Int("\(json["hrAvg"] ?? "")")
        self.hrr          = Int("\(json["hrr"]   ?? "")")
        self.hrv          = Double("\(json["hrv"] ?? "")").flatMap { $0.isFinite ? $0 : nil }
        self.distance      = Double("\(json["distance"] ?? "")").flatMap { $0.isFinite ? $0 : nil }
        self.elevationGain = Int("\(json["elevationGain"] ?? "")")

        if let rawChart = json["chart"] as? [[String: Any]] {
            self.chart = rawChart.compactMap { p -> HrPoint? in
                guard let v = Double("\(p["v"] ?? "")"), v.isFinite else { return nil }
                return HrPoint(time: p["t"] as? String, value: v)
            }
        } else {
            self.chart = []
        }
    }

    var hasChartData: Bool { chart.count >= 2 }

    // MARK: - Edwards TRIMP (portiert aus training_review.dart)

    /// Berechnet Edwards' TRIMP anhand der HR-Kurve und hrMax.
    var edwardsTrimp: Double? {
        guard hasChartData, let maxHR = hrMax, maxHR > 0 else { return nil }
        let valid = chart.filter { $0.value > 0 }
        guard !valid.isEmpty else { return nil }

        var intervalMin: Double = 0
        if valid.count >= 2, let t1 = valid.first?.time, let t2 = valid.last?.time,
           // APIDate versteht auch ISO-Werte mit Millisekunden
           let dt1 = APIDate.parse(t1),
           let dt2 = APIDate.parse(t2) {
            let sec = dt2.timeIntervalSince(dt1)
            if sec > 0 { intervalMin = (sec / Double(valid.count - 1)) / 60 }
        }
        if intervalMin <= 0 {
            var totalMin: Double = 0
            if let dur = duration, !dur.isEmpty {
                let parts = dur.split(separator: ":").compactMap { Int($0) }
                if parts.count >= 2 {
                    totalMin = Double(parts[0]) * 60 + Double(parts[1])
                    if parts.count >= 3 { totalMin += Double(parts[2]) / 60 }
                }
            }
            if totalMin <= 0 { totalMin = Double(valid.count) / 60 }
            intervalMin = totalMin / Double(valid.count)
        }
        guard intervalMin > 0 else { return nil }

        var trimp: Double = 0
        for p in valid {
            let pct = p.value / Double(maxHR)
            let factor: Double
            if      pct >= 0.9 { factor = 5 }
            else if pct >= 0.8 { factor = 4 }
            else if pct >= 0.7 { factor = 3 }
            else if pct >= 0.6 { factor = 2 }
            else if pct >= 0.5 { factor = 1 }
            else               { factor = 0 }
            trimp += intervalMin * factor
        }
        return trimp > 0 ? trimp : nil
    }

    static func trimpRating(_ t: Double) -> String {
        if t < 50  { return "Leicht" }
        if t < 100 { return "Moderat" }
        if t < 150 { return "Mittel" }
        if t < 200 { return "Hart" }
        if t < 300 { return "Sehr hart" }
        return "Extrem"
    }

    static func trimpColor(_ t: Double) -> Color {
        if t < 50  { return Color(hex: 0x4CAF50) }
        if t < 100 { return Color(hex: 0x8BC34A) }
        if t < 150 { return Color(hex: 0xFFC107) }
        if t < 200 { return Color(hex: 0xFF9800) }
        if t < 300 { return Color(hex: 0xFF5722) }
        return Color(hex: 0xF44336)
    }

    // Hashable
    static func == (l: Self, r: Self) -> Bool { l.id == r.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Fester gregorianischer Kalender in Schweizer Zeit — der Gerätekalender
    /// (z.B. hebräisch mit 13 Monaten) darf die Anzeige nicht beeinflussen.
    static let displayCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "de_CH")
        c.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .current
        return c
    }()

    // Datumsformat-Hilfsmethode
    func formattedDate() -> String {
        guard hasValidDate else { return "Datum unbekannt" }
        let months = ["Jan","Feb","Mär","Apr","Mai","Jun","Jul","Aug","Sep","Okt","Nov","Dez"]
        let c = Self.displayCalendar
        let m = c.component(.month, from: date) - 1
        let d = c.component(.day,   from: date)
        let y = c.component(.year,  from: date)
        guard months.indices.contains(m) else { return "\(d). \(y)" }
        return "\(d). \(months[m]) \(y)"
    }

    /// Startzeit der Aufzeichnung („07:04") — leer, wenn nur ein Datum
    /// ohne Uhrzeit vorliegt (Termine ohne echte Startzeit stehen auf
    /// Mitternacht und würden sonst „00:00" vortäuschen).
    func formattedStartTime() -> String? {
        guard hasValidDate else { return nil }
        let c = Self.displayCalendar
        let comps = c.dateComponents([.hour, .minute, .second], from: date)
        if (comps.hour ?? 0) == 0, (comps.minute ?? 0) == 0, (comps.second ?? 0) == 0 {
            return nil
        }
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    /// Datum mit Startzeit, sofern vorhanden: „1. Sep 2026 · 07:04".
    func formattedDateTime() -> String {
        if let t = formattedStartTime() { return "\(formattedDate()) · \(t)" }
        return formattedDate()
    }
}

// MARK: - PerformanceNavTarget (NavigationLink Wrapper)

/// Kapselt Item + Sektionsname für die programmatische Navigation.
struct PerformanceNavTarget: Hashable, Identifiable {
    let sectionTitle: String
    let item:         PerformanceItem
    var id: String { "\(sectionTitle)-\(item.name)" }
    static func == (l: Self, r: Self) -> Bool { l.sectionTitle == r.sectionTitle && l.item == r.item }
    func hash(into hasher: inout Hasher) { hasher.combine(sectionTitle); hasher.combine(item) }
}

// MARK: - Datums-Parser

/// Robuster Parser für API-Datumsstrings. Das Backend liefert je nach
/// Spaltentyp unterschiedliche Formate: `datetime` → ISO 8601 **mit
/// Millisekunden** ("2026-05-12T10:00:00.000Z", von NestJS serialisiert),
/// `date` → "yyyy-MM-dd". Fixe POSIX-Locale + gregorianischer Kalender,
/// damit das Parsing vom Gerätekalender unabhängig ist.
enum APIDate {
    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso = ISO8601DateFormatter()

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = format
        return f
    }
    private static let yyyyMMddHHmmss = formatter("yyyy-MM-dd HH:mm:ss")
    private static let yyyyMMdd       = formatter("yyyy-MM-dd")

    static func parse(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        return isoFractional.date(from: raw)
            ?? iso.date(from: raw)
            ?? yyyyMMddHHmmss.date(from: raw)
            ?? yyyyMMdd.date(from: raw)
    }
}
