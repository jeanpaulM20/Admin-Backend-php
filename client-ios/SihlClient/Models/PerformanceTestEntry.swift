import Foundation

/// Ein einzelner Leistungstest (alle Messwerte eines Datums).
struct PerformanceTestEntry: Identifiable {
    struct Value {
        let label: String   // z. B. "Liegestütze" (Label vom Backend)
        let value: String
        let unit:  String
    }

    let date:   String      // Rohdatum aus dem Backend
    let values: [Value]     // in Backend-Reihenfolge (Sektionen)

    var id: String { date }

    /// Messwert per Backend-Label (z. B. "Gesamtpunkte").
    func value(_ label: String) -> String? {
        values.first(where: { $0.label == label })?.value
    }

    /// Baut aus der Sektions-Antwort pro Datum einen Test.
    static func from(sections: [[String: Any]]) -> [PerformanceTestEntry] {
        var order: [String] = []
        var byDate: [String: [Value]] = [:]
        for section in sections {
            for metric in (section["data"] as? [[String: Any]]) ?? [] {
                let label = (metric["key"] as? String) ?? ""
                let unit  = (metric["unit"] as? String) ?? ""
                for point in (metric["history"] as? [[String: Any]]) ?? [] {
                    guard let date = point["date"] as? String, !date.isEmpty,
                          let raw = point["value"], !(raw is NSNull) else { continue }
                    if byDate[date] == nil { order.append(date); byDate[date] = [] }
                    byDate[date]?.append(Value(label: label, value: "\(raw)", unit: unit))
                }
            }
        }
        let entries = order.map { PerformanceTestEntry(date: $0, values: byDate[$0] ?? []) }
        // Neuester zuerst
        return entries.sorted {
            (ZurichTime.parseTimestamp($0.date) ?? .distantPast) > (ZurichTime.parseTimestamp($1.date) ?? .distantPast)
        }
    }
}
