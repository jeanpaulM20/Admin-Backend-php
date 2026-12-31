import Foundation
import CoreLocation

/// Eine Nachricht im Touren-Assistenten; Antworten können eine
/// berechnete Route tragen (KONZEPT-TOUREN-CHAT.md, C1).
struct AssistantMessage: Identifiable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    let text: String
    var route: TourDetail? = nil
    /// Planungspunkte der Route — damit lässt sie sich im Planer anpassen.
    var plan: RoutePlan? = nil
    /// Lokale Fehlermeldung der App — wird nie als Verlauf ans Backend gesendet.
    var isLocalError = false
}

/// Eine Route als Planung: Punkte in Reihenfolge, Aktivität, Rundkurs.
/// Der Routenplaner berechnet daraus dieselbe Route und lässt sie ändern.
struct RoutePlan {
    let name: String
    let points: [CLLocationCoordinate2D]
    let activity: RoundtripActivity
    let roundtrip: Bool

    init(name: String, points: [CLLocationCoordinate2D], activity: RoundtripActivity, roundtrip: Bool) {
        self.name = name
        self.points = points
        self.activity = activity
        self.roundtrip = roundtrip
    }

    init?(json: [String: Any]?, name: String) {
        guard let json else { return nil }
        let points: [CLLocationCoordinate2D] = (json["points"] as? [[String: Any]] ?? []).compactMap {
            guard let lat = Double("\($0["lat"] ?? "")"), lat.isFinite, (-90...90).contains(lat),
                  let lon = Double("\($0["lon"] ?? "")"), lon.isFinite, (-180...180).contains(lon)
            else { return nil }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        guard points.count >= 2, points.count <= RoutePlannerModel.maxPoints else { return nil }
        self.init(name: name, points: points,
                  activity: RoundtripActivity(rawValue: json["activity"] as? String ?? "") ?? .wandern,
                  roundtrip: (json["roundtrip"] as? Bool) ?? false)
    }
}
