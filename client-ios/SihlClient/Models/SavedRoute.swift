import Foundation
import CoreLocation

/// Eine gespeicherte Planung: die gesetzten Punkte (zum Weiterbearbeiten)
/// und die Kennzahlen der berechneten Route. Die Geometrie kommt erst mit
/// dem Detail (`SavedRouteRepository.detail`).
struct SavedRoute: Identifiable, Hashable {
    let id: Int
    let name: String
    let activity: RoundtripActivity
    let roundtrip: Bool
    let points: [CLLocationCoordinate2D]
    let distanceKm: Double?
    let elevationGain: Int?
    let elevationLoss: Int?
    let durationMin: Int?
    let difficulty: String?

    init(id: Int, name: String, activity: RoundtripActivity, roundtrip: Bool,
         points: [CLLocationCoordinate2D], distanceKm: Double?, elevationGain: Int?,
         elevationLoss: Int?, durationMin: Int?, difficulty: String?) {
        self.id = id
        self.name = name
        self.activity = activity
        self.roundtrip = roundtrip
        self.points = points
        self.distanceKm = distanceKm
        self.elevationGain = elevationGain
        self.elevationLoss = elevationLoss
        self.durationMin = durationMin
        self.difficulty = difficulty
    }

    init?(json: [String: Any]) {
        guard let id = Int("\(json["id"] ?? "")"),
              let name = json["name"] as? String else { return nil }
        let points: [CLLocationCoordinate2D] = (json["points"] as? [[String: Any]] ?? []).compactMap {
            guard let lat = Double("\($0["lat"] ?? "")"),
                  let lon = Double("\($0["lon"] ?? "")") else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        guard points.count >= 2 else { return nil }
        self.init(
            id: id, name: name,
            activity: RoundtripActivity(rawValue: json["activity"] as? String ?? "") ?? .wandern,
            roundtrip: (json["roundtrip"] as? Bool) ?? ((json["roundtrip"] as? Int) == 1),
            points: points,
            distanceKm: Double("\(json["distanceKm"] ?? "")"),
            elevationGain: Int("\(json["elevationGain"] ?? "")"),
            elevationLoss: Int("\(json["elevationLoss"] ?? "")"),
            durationMin: Int("\(json["durationMin"] ?? "")"),
            difficulty: json["difficulty"] as? String)
    }

    static func == (l: Self, r: Self) -> Bool { l.id == r.id && l.name == r.name }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// „12.4 km · ↑430 ↓410 m · 3 Std 10 Min"
    var statsLine: String {
        var parts: [String] = []
        if let km = distanceKm { parts.append(TourFormat.distance(km)) }
        if let gain = elevationGain {
            parts.append(elevationLoss.map { "↑\(gain) ↓\($0) m" } ?? "↑\(gain) m")
        }
        if let min = durationMin { parts.append(TourFormat.duration(min)) }
        return parts.joined(separator: " · ")
    }
}
