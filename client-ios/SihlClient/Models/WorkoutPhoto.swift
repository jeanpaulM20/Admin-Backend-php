import Foundation

/// Ein Galerie-Eintrag: Foto plus die Werte der Trainingseinheit
/// (KONZEPT-TRAININGS-GALERIE.md, F1).
struct WorkoutPhoto: Identifiable, Hashable {
    let id: Int             // photoId
    let reviewId: Int
    let activity: String    // "Joggen", "Wandern", …
    let date: Date?
    let duration: String?   // "HH:mm:ss"
    let distanceMeters: Int?
    let elevationGain: Int?
    let avgHr: Int?

    init?(json: [String: Any]) {
        guard let id = Int("\(json["photoId"] ?? "")"),
              let reviewId = Int("\(json["reviewId"] ?? "")") else { return nil }
        self.id = id
        self.reviewId = reviewId
        self.activity = json["activity"] as? String ?? ""
        self.date = APIDate.parse("\(json["date"] ?? "")")
        self.duration = json["duration"] as? String
        self.distanceMeters = Int("\(json["distanceMeters"] ?? "")")
        self.elevationGain = Int("\(json["elevationGain"] ?? "")")
        self.avgHr = Int("\(json["avgHr"] ?? "")")
    }

    /// Passende Aufnahme-Aktivität, um dieselbe Einheit erneut zu starten.
    var workoutActivity: WorkoutActivity {
        WorkoutActivity(rawValue: activity) ?? .joggen
    }

    /// Startzeit „09:04" — nil, wenn nur ein Datum ohne echte Uhrzeit
    /// vorliegt (Mitternacht würde sonst „00:00" vortäuschen).
    var startTimeText: String? {
        guard let date else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        if (c.hour ?? 0) == 0, (c.minute ?? 0) == 0, (c.second ?? 0) == 0 { return nil }
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    var distanceText: String? {
        guard let m = distanceMeters, m > 0 else { return nil }
        return m >= 1000 ? String(format: "%.1f km", Double(m) / 1000) : "\(m) m"
    }

    /// Kurzform der Dauer: "46:12" statt "00:46:12".
    var durationText: String? {
        guard let d = duration else { return nil }
        let parts = d.split(separator: ":").map(String.init)
        guard parts.count == 3 else { return d }
        return parts[0] == "00" ? "\(parts[1]):\(parts[2])" : d
    }
}
