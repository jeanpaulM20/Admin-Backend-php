import Foundation
import CoreLocation

// MARK: - TourService

/// Touren-Discovery (T1) + Rundtouren-Generator (T4, BRouter/OSM).
/// Datenquelle: OpenStreetMap (ODbL) über den Backend-Proxy.
struct TourService {
    static let shared = TourService()
    private init() {}

    func tours(clientId: String, lat: Double, lon: Double,
               radiusKm: Double, activity: TourActivity) async throws -> [Tour] {
        try await APIClient.shared
            .getJSONArray("/api/client/tours/\(clientId)?lat=\(lat)&lon=\(lon)&radiusKm=\(radiusKm)&activity=\(activity.rawValue)",
                          timeout: 45)
            .compactMap { Tour(json: $0) }
    }

    func detail(clientId: String, tourId: String) async throws -> TourDetail? {
        guard let json = try await APIClient.shared
            .getJSONObject("/api/client/tours/\(clientId)/\(tourId)", timeout: 60) else { return nil }
        return TourDetail(json: json)
    }

    /// Rundtour ab Startpunkt generieren (T4, geordnete Route inkl. Höhen).
    func roundtrip(clientId: String, lat: Double, lon: Double,
                   distanceKm: Double, activity: RoundtripActivity) async throws -> TourDetail? {
        let body: [String: Any] = [
            "lat": lat, "lon": lon, "distanceKm": distanceKm,
            "activity": activity.rawValue,
        ]
        guard let json = try await APIClient.shared
            .postJSONObject("/api/client/tours/roundtrip/\(clientId)", body: body, timeout: 60) else { return nil }
        return TourDetail(json: json)
    }

    /// Routenplaner: Start → Zwischenpunkte → Ziel in dieser Reihenfolge,
    /// Wirft `UnreachableRoutePoint`, wenn ein einzelner Punkt nicht erreichbar ist.
    /// Wegeführung je Aktivität (BRouter, inkl. Höhen und Abstieg).
    /// `roundtrip` führt vom letzten Punkt zurück zum Start.
    func plannedRoute(clientId: String, points: [CLLocationCoordinate2D],
                      activity: RoundtripActivity, roundtrip: Bool) async throws -> PlannedRoute? {
        let body: [String: Any] = [
            "points": points.map { ["lat": $0.latitude, "lon": $0.longitude] },
            "activity": activity.rawValue,
            "roundtrip": roundtrip,
        ]
        let response: [String: Any]?
        do {
            response = try await APIClient.shared
                .postJSONObject("/api/client/tours/route/\(clientId)", body: body, timeout: 45)
        } catch let api as APIError where api.statusCode == 422 {
            // 422 mit pointIndex: genau dieser Punkt ist nicht erreichbar
            if let raw = api.body,
               let info = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
               let index = info["pointIndex"] as? Int {
                throw UnreachableRoutePoint(index: index, message: api.message)
            }
            throw api
        }
        guard let json = response, let detail = TourDetail(json: json) else { return nil }
        let off = (json["waypoints"] as? [[String: Any]] ?? []).map { Int("\($0["offRouteM"] ?? "")") }
        return PlannedRoute(detail: detail, offRouteM: off)
    }

    // MARK: - Demo-Daten (Demo-Modus: kein Backend-Zugriff)

    private static func demoCatalog(_ activity: TourActivity) -> [[String: Any]] {
        switch activity {
        case .wandern: return [
            ["id": "demo-t1", "name": "Sihluferweg Adliswil–Langnau", "activity": "hiking",
             "network": "lwn", "distanceKm": 6.8, "durationMin": 97, "difficulty": "Leicht",
             "lat": 47.309, "lon": 8.53],
            ["id": "demo-t2", "name": "Uetliberg Panoramaweg", "activity": "hiking",
             "network": "rwn", "distanceKm": 12.4, "durationMin": 177, "difficulty": "Mittel",
             "lat": 47.35, "lon": 8.49]]
        case .bergtour: return [
            ["id": "demo-b1", "name": "Rigi Kaltbad – Rigi Kulm", "activity": "alpine_hiking",
             "network": "rwn", "distanceKm": 2.6, "durationMin": 62, "difficulty": "Mittel",
             "lat": 47.045, "lon": 8.466]]
        case .joggen: return [
            ["id": "demo-j1", "name": "Helsana Trail Adliswil blau", "activity": "running",
             "distanceKm": 5.4, "durationMin": 41, "difficulty": "Leicht",
             "lat": 47.312, "lon": 8.524],
            ["id": "demo-j2", "name": "Sihlrunde", "activity": "running",
             "distanceKm": 8.2, "durationMin": 62, "difficulty": "Mittel",
             "lat": 47.33, "lon": 8.52]]
        case .rennrad: return [
            ["id": "demo-r1", "name": "Zürichsee-Runde Süd", "activity": "bicycle",
             "network": "rcn", "distanceKm": 42.0, "durationMin": 168, "difficulty": "Schwer",
             "lat": 47.28, "lon": 8.56]]
        case .mtb: return [
            ["id": "demo-m1", "name": "Triemlitrail", "activity": "mtb",
             "distanceKm": 4.8, "durationMin": 24, "difficulty": "Leicht",
             "lat": 47.36, "lon": 8.49],
            ["id": "demo-m2", "name": "Adlisberg Trail", "activity": "mtb",
             "distanceKm": 6.5, "durationMin": 33, "difficulty": "Leicht",
             "lat": 47.37, "lon": 8.58]]
        case .vitaparcours: return [
            ["id": "demo-v1", "name": "Vitaparcours Entlisberg", "activity": "fitness_trail",
             "distanceKm": 2.3, "durationMin": 33, "difficulty": "Leicht",
             "lat": 47.34, "lon": 8.53]]
        case .finnenbahn: return [
            ["id": "demo-f1", "name": "Finnenbahn Allmend Brunau", "activity": "finnenbahn",
             "distanceKm": 0.4, "surface": "woodchips", "lit": true,
             "official": ["belag": "Sägemehl", "beleuchtung": "ja, bis 22 Uhr",
                          "gelaendeinfo": "Länge: 400 m / Höhendifferenz: 3 m",
                          "garderobe": "Sportanlage Allmend"],
             "lat": 47.353, "lon": 8.525]]
        }
    }

    static func demoTours(activity: TourActivity) -> [Tour] {
        demoCatalog(activity).compactMap { Tour(json: $0) }
    }

    static func demoDetail(_ id: String) -> TourDetail? {
        let all = TourActivity.allCases.flatMap { demoCatalog($0) }
        guard let t = all.first(where: { ($0["id"] as? String) == id }),
              let lat = t["lat"] as? Double, let lon = t["lon"] as? Double else { return nil }
        // Kreisförmige Demo-Geometrie mit passendem Umfang um den Tour-Mittelpunkt
        let km = t["distanceKm"] as? Double ?? 5
        let rKm = km / (2 * .pi)
        let latKm = 110.574, lonKm = 111.32 * cos(lat * .pi / 180)
        var seg: [[String: Any]] = []
        for i in 0...60 {
            let phi = Double(i) / 60 * 2 * .pi
            seg.append(["lat": lat + (rKm / latKm) * cos(phi),
                        "lon": lon + (rKm / lonKm) * sin(phi)])
        }
        var json = t
        json["description"] = "Demo-Route."
        json["segments"] = [seg]
        return TourDetail(json: json)
    }

    /// Demo-Planung: Luftlinien zwischen den Punkten — ohne Wegeführung und
    /// Höhen, damit keine falschen Zahlen entstehen (Hinweis in `description`).
    static func demoPlannedRoute(points input: [CLLocationCoordinate2D],
                                 activity: RoundtripActivity, roundtrip: Bool) -> TourDetail {
        let points = roundtrip ? input + input.prefix(1) : input
        var km = 0.0
        for i in points.indices.dropFirst() {
            km += CLLocation(latitude: points[i - 1].latitude, longitude: points[i - 1].longitude)
                .distance(from: CLLocation(latitude: points[i].latitude, longitude: points[i].longitude)) / 1000
        }
        let rounded = (km * 10).rounded() / 10
        // Demo-Abbiegehinweise an den Zwischenpunkten aus dem Knickwinkel
        var hints: [TurnHint] = []
        var at = 0.0
        for i in points.indices.dropFirst() {
            at += CLLocation(latitude: points[i - 1].latitude, longitude: points[i - 1].longitude)
                .distance(from: CLLocation(latitude: points[i].latitude, longitude: points[i].longitude))
            guard i + 1 < points.count else { break }
            let a = bearing(points[i - 1], points[i]), b = bearing(points[i], points[i + 1])
            var turn = b - a
            if turn > 180 { turn -= 360 } else if turn < -180 { turn += 360 }
            let kind: TurnHint.Turn? = abs(turn) < 25 ? nil
                : turn < -110 ? .sharpLeft : turn < -55 ? .left : turn < 0 ? .slightLeft
                : turn > 110 ? .sharpRight : turn > 55 ? .right : .slightRight
            if let kind { hints.append(TurnHint(at: at, coordinate: points[i], turn: kind)) }
        }
        return TourDetail(
            id: "plan-demo-\(points.count)-\(rounded)",
            name: "Geplante Route",
            activity: activity.osmValue,
            description: "Demo: Luftlinie ohne Wegeführung und Höhen.",
            distanceKm: rounded,
            durationMin: Int(km / activity.kmh * 60),
            difficulty: km < 8 ? "Leicht" : (km < 16 ? "Mittel" : "Schwer"),
            segments: [points], hints: hints)
    }

    private static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2), x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Demo-Rundtour: Kreis um den Startpunkt mit synthetischem Höhenprofil.
    static func demoRoundtrip(lat: Double, lon: Double, distanceKm: Double,
                              activity: RoundtripActivity) -> TourDetail {
        let rKm = distanceKm / (2 * .pi)
        let latKm = 110.574, lonKm = 111.32 * cos(lat * .pi / 180)
        let cLat = lat + rKm / latKm
        var seg: [[String: Any]] = []
        for i in 0...72 {
            let phi = Double(i) / 72 * 2 * .pi + .pi
            seg.append([
                "lat": cLat + (rKm / latKm) * cos(phi),
                "lon": lon + (rKm / lonKm) * sin(phi),
                "ele": 460 + 40 * sin(phi * 2),
            ])
        }
        return TourDetail(json: [
            "id": "rt-demo", "name": String(format: "Rundtour · %.1f km", distanceKm),
            "activity": activity.osmValue,
            "distanceKm": distanceKm,
            "durationMin": Int(distanceKm / activity.kmh * 60),
            "difficulty": distanceKm < 8 ? "Leicht" : (distanceKm < 16 ? "Mittel" : "Schwer"),
            "elevationGain": 120,
            "segments": [seg],
        ])!
    }
}
