import Foundation
import CoreLocation

// MARK: - Modelle

/// Aktivitäten der Touren-Discovery. Der Rohwert ist zugleich der
/// API-Parameter des Backend-Proxys (dort auf Overpass-Selektoren gemappt).
enum TourActivity: String, CaseIterable, Identifiable {
    case wandern, bergtour, joggen, rennrad, mtb, vitaparcours, finnenbahn

    var id: String { rawValue }

    var label: String {
        switch self {
        case .wandern:      return "Wandern"
        case .bergtour:     return "Bergtour"
        case .joggen:       return "Joggen"
        case .rennrad:      return "Rennrad"
        case .mtb:          return "MTB"
        case .vitaparcours: return "Vita Parcours"
        case .finnenbahn:   return "Finnenbahn"
        }
    }

    var icon: String {
        switch self {
        case .wandern:      return "figure.hiking"
        case .bergtour:     return "mountain.2.fill"
        case .joggen:       return "figure.run"
        case .rennrad:      return "bicycle"
        case .mtb:          return "figure.outdoor.cycle"
        case .vitaparcours: return "figure.strengthtraining.functional"
        case .finnenbahn:   return "figure.track.and.field"
        }
    }

    /// Passende Aufnahme-Aktivität für den Workout-Recorder.
    var workoutActivity: WorkoutActivity {
        switch self {
        case .wandern, .vitaparcours: return .wandern
        case .bergtour:               return .bergtour
        case .joggen, .finnenbahn:    return .joggen
        case .rennrad:                return .rad
        case .mtb:                    return .mtb
        }
    }

    /// Vorauswahl im Rundtouren-Generator passend zur Discovery-Aktivität.
    var roundtrip: RoundtripActivity {
        switch self {
        case .wandern, .vitaparcours: return .wandern
        case .bergtour:               return .bergtour
        case .joggen, .finnenbahn:    return .joggen
        case .rennrad:                return .rennrad
        case .mtb:                    return .mtb
        }
    }

    /// Aktivität aus dem Backend-Wert (`activity` in Tour/TourDetail).
    init(backendValue: String) {
        switch backendValue {
        case "bicycle":       self = .rennrad
        case "mtb":           self = .mtb
        case "alpine_hiking": self = .bergtour
        case "running":       self = .joggen
        case "fitness_trail": self = .vitaparcours
        case "finnenbahn":    self = .finnenbahn
        default:              self = .wandern
        }
    }
}

/// Aktivitäten des Rundtouren-Generators — alles, was BRouter sinnvoll
/// routen kann. Vita Parcours und Finnenbahnen sind feste Anlagen und
/// darum bewusst nicht generierbar. Rohwert = API-Parameter.
enum RoundtripActivity: String, CaseIterable, Identifiable {
    case wandern, bergtour, joggen, rennrad, gravel, mtb

    var id: String { rawValue }

    var label: String {
        switch self {
        case .wandern:  return "Wandern"
        case .bergtour: return "Bergtour"
        case .joggen:   return "Joggen"
        case .rennrad:  return "Rennrad"
        case .gravel:  return "Gravel"
        case .mtb:     return "MTB"
        }
    }

    var icon: String {
        switch self {
        case .wandern:  return "figure.hiking"
        case .bergtour: return "mountain.2.fill"
        case .joggen:   return "figure.run"
        case .rennrad:  return "bicycle"
        case .gravel:  return "bicycle.circle"
        case .mtb:     return "figure.outdoor.cycle"
        }
    }

    /// Richtgeschwindigkeit für die Demo-Dauerberechnung (km/h).
    var kmh: Double {
        switch self {
        case .wandern:  return 4.2
        case .bergtour: return 3
        case .joggen:   return 8
        case .rennrad: return 20
        case .gravel:  return 16
        case .mtb:     return 12
        }
    }

    /// Backend-Aktivitätswert der generierten Route (Icons/Recorder-Mapping).
    var osmValue: String {
        switch self {
        case .wandern:  return "hiking"
        case .bergtour: return "alpine_hiking"
        case .joggen:   return "running"
        case .rennrad, .gravel: return "bicycle"
        case .mtb:     return "mtb"
        }
    }
}

/// Icon je Backend-Aktivitätswert (`activity` in Tour/TourDetail).
func tourActivityIcon(_ activity: String) -> String {
    TourActivity(backendValue: activity).icon
}

/// Eine markierte Route aus OSM (Listen-Eintrag der Touren-Discovery).
struct Tour: Identifiable, Hashable {
    let id: String
    let name: String
    let ref: String?
    let activity: String        // "hiking" | "bicycle"
    let network: String?        // lwn/rwn/nwn = lokal/regional/national
    let distanceKm: Double?
    let durationMin: Int?
    let difficulty: String?
    let lat: Double
    let lon: Double

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String ?? (json["id"]).map({ "\($0)" }),
              let name = json["name"] as? String,
              let lat = Double("\(json["lat"] ?? "")"),
              let lon = Double("\(json["lon"] ?? "")") else { return nil }
        self.id = id
        self.name = name
        self.ref = json["ref"] as? String
        self.activity = json["activity"] as? String ?? "hiking"
        self.network = json["network"] as? String
        self.distanceKm = Double("\(json["distanceKm"] ?? "")")
        self.durationMin = Int("\(json["durationMin"] ?? "")")
        self.difficulty = json["difficulty"] as? String
        self.lat = lat
        self.lon = lon
    }

    static func == (l: Self, r: Self) -> Bool { l.id == r.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var networkLabel: String? { TourDetail.networkLabel(network) }
}

/// Offizielle Anlagen-Infos der Stadt Zürich (Open Data, CC0) —
/// nur für Anlagen im Stadtgebiet vorhanden.
struct OfficialInfo: Hashable {
    let belag: String?
    let beleuchtung: String?
    let gelaendeinfo: String?
    let garderobe: String?
    let kontakt: String?

    init?(json: [String: Any]?) {
        guard let json else { return nil }
        belag = json["belag"] as? String
        beleuchtung = json["beleuchtung"] as? String
        gelaendeinfo = json["gelaendeinfo"] as? String
        garderobe = json["garderobe"] as? String
        kontakt = json["kontakt"] as? String
        if [belag, beleuchtung, gelaendeinfo, garderobe, kontakt].allSatisfy({ $0 == nil }) {
            return nil
        }
    }
}

/// Abbiegehinweis an einer Stelle der Route (Phase 5.3), vom Routing-Server.
struct TurnHint: Hashable, Identifiable {
    enum Turn: String {
        case left = "TL", slightLeft = "TSLL", sharpLeft = "TSHL"
        case right = "TR", slightRight = "TSLR", sharpRight = "TSHR"
        case keepLeft = "KL", keepRight = "KR", uTurn = "TU"
        case roundabout = "RNDB", roundaboutLeft = "RNLB", exitLeft = "EL", exitRight = "ER"
    }

    /// Meter ab Start der Route
    let at: Double
    let coordinate: CLLocationCoordinate2D
    let turn: Turn
    let exit: Int?

    /// Eindeutig auch bei gleicher Stelle (Kreisel + Ausfahrt am selben Punkt)
    var id: String { "\(at)-\(turn.rawValue)-\(coordinate.latitude)-\(coordinate.longitude)" }

    init(at: Double, coordinate: CLLocationCoordinate2D, turn: Turn, exit: Int? = nil) {
        self.at = at
        self.coordinate = coordinate
        self.turn = turn
        self.exit = exit
    }

    init?(json: [String: Any]) {
        guard let at = Double("\(json["at"] ?? "")"),
              let lat = Double("\(json["lat"] ?? "")"),
              let lon = Double("\(json["lon"] ?? "")"),
              let turn = Turn(rawValue: json["turn"] as? String ?? "") else { return nil }
        self.init(at: at, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                  turn: turn, exit: Int("\(json["exit"] ?? "")"))
    }

    static func == (l: Self, r: Self) -> Bool { l.id == r.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Kurzform für Banner und Ansage („links", „im Kreisel die 2. Ausfahrt").
    var phrase: String {
        switch turn {
        case .left:            return "links"
        case .slightLeft:      return "halb links"
        case .sharpLeft:       return "scharf links"
        case .right:           return "rechts"
        case .slightRight:     return "halb rechts"
        case .sharpRight:      return "scharf rechts"
        case .keepLeft:        return "links halten"
        case .keepRight:       return "rechts halten"
        case .uTurn:           return "wenden"
        case .roundabout, .roundaboutLeft:
            return exit.map { "im Kreisel die \($0). Ausfahrt" } ?? "in den Kreisel"
        case .exitLeft:        return "links abfahren"
        case .exitRight:       return "rechts abfahren"
        }
    }

    /// SF-Symbol für das Banner.
    var symbol: String {
        switch turn {
        case .left, .sharpLeft, .exitLeft:            return "arrow.turn.up.left"
        case .slightLeft, .keepLeft:                   return "arrow.up.left"
        case .right, .sharpRight, .exitRight:          return "arrow.turn.up.right"
        case .slightRight, .keepRight:                 return "arrow.up.right"
        case .uTurn:                                   return "arrow.uturn.down"
        case .roundabout, .roundaboutLeft:             return "arrow.triangle.2.circlepath"
        }
    }
}

/// Detail einer Route: Geometrie als Segmente. OSM-Relationen liefern die
/// Segmente ungeordnet; generierte Rundtouren (T4) und GPX-Importe sind
/// geordnet (ein Segment bzw. Segmentfolge).
struct TourDetail: Identifiable, Hashable {
    let id: String
    let name: String
    let activity: String
    let network: String?
    let operatorName: String?
    let description: String?
    let distanceKm: Double?
    let durationMin: Int?
    let difficulty: String?
    let elevationGain: Int?
    /// Abstieg in Metern — nur bei gerouteten Strecken (Planer, Rundtour, A→B).
    let elevationLoss: Int?
    let surface: String?
    let lit: Bool?
    let official: OfficialInfo?
    let segments: [[CLLocationCoordinate2D]]
    /// Höhen je Segmentpunkt (parallel zu `segments`), falls die Quelle sie liefert.
    let elevations: [[Double?]]
    /// Abbiegehinweise (nur geroutete Strecken).
    let hints: [TurnHint]
    /// Segmente in Laufreihenfolge (geroutet, GPX). OSM-Relationen liefern
    /// ihre Wege ungeordnet — dann gibt es Overlay und Abstand, aber keinen
    /// Fortschritt entlang der Route.
    let ordered: Bool
    /// Gesetzte Punkte (Start, Zwischenpunkte, Ziel) — Planer, Meine Routen,
    /// Assistent; für „nächster Punkt" in der Aufzeichnung. OSM/GPX: leer.
    var waypoints: [CLLocationCoordinate2D] = []
    /// Aus einer GPX-Datei importiert — keine OSM-Quellenangabe
    var isImported = false

    init(id: String, name: String, activity: String, network: String? = nil,
         operatorName: String? = nil, description: String? = nil,
         distanceKm: Double? = nil, durationMin: Int? = nil,
         difficulty: String? = nil, elevationGain: Int? = nil, elevationLoss: Int? = nil,
         surface: String? = nil, lit: Bool? = nil, official: OfficialInfo? = nil,
         segments: [[CLLocationCoordinate2D]], elevations: [[Double?]] = [], hints: [TurnHint] = [],
         ordered: Bool = true) {
        self.id = id
        self.name = name
        self.activity = activity
        self.network = network
        self.operatorName = operatorName
        self.description = description
        self.distanceKm = distanceKm
        self.durationMin = durationMin
        self.difficulty = difficulty
        self.elevationGain = elevationGain
        self.elevationLoss = elevationLoss
        self.surface = surface
        self.lit = lit
        self.official = official
        self.segments = segments
        self.elevations = elevations
        self.hints = hints
        self.ordered = ordered
    }

    init?(json: [String: Any]) {
        guard let name = json["name"] as? String else { return nil }
        var segs: [[CLLocationCoordinate2D]] = []
        var eles: [[Double?]] = []
        for seg in (json["segments"] as? [[[String: Any]]] ?? []) {
            var coords: [CLLocationCoordinate2D] = []
            var segEles: [Double?] = []
            for p in seg {
                // Nur endliche, plausible Werte übernehmen
                guard let lat = Double("\(p["lat"] ?? "")"), lat.isFinite, (-90...90).contains(lat),
                      let lon = Double("\(p["lon"] ?? "")"), lon.isFinite, (-180...180).contains(lon)
                else { continue }
                coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
                let ele = Double("\(p["ele"] ?? "")")
                segEles.append(ele.flatMap { $0.isFinite && (-500...9000).contains($0) ? $0 : nil })
            }
            if coords.count >= 2 { segs.append(coords); eles.append(segEles) }
        }
        self.init(
            id: "\(json["id"] ?? UUID().uuidString)",
            name: name,
            activity: json["activity"] as? String ?? "hiking",
            network: json["network"] as? String,
            operatorName: json["operator"] as? String,
            description: json["description"] as? String,
            distanceKm: Double("\(json["distanceKm"] ?? "")"),
            durationMin: Int("\(json["durationMin"] ?? "")"),
            difficulty: json["difficulty"] as? String,
            elevationGain: Int("\(json["elevationGain"] ?? "")"),
            elevationLoss: Int("\(json["elevationLoss"] ?? "")"),
            surface: json["surface"] as? String,
            lit: json["lit"] as? Bool,
            official: OfficialInfo(json: json["official"] as? [String: Any]),
            segments: segs, elevations: eles,
            hints: (json["hints"] as? [[String: Any]] ?? []).compactMap { TurnHint(json: $0) },
            // Backend: generated = geroutet (Planer, Rundtour, A→B, gespeichert);
            // OSM-Relationen kommen ohne das Flag → ungeordnet
            ordered: (json["generated"] as? Bool) == true || segs.count == 1
        )
    }

    static func == (l: Self, r: Self) -> Bool { l.id == r.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var networkLabel: String? { Self.networkLabel(network) }

    static func networkLabel(_ network: String?) -> String? {
        switch network {
        case "lwn", "lcn": return "Lokale Route"
        case "rwn", "rcn": return "Regionale Route"
        case "nwn", "ncn": return "Nationale Route"
        default:           return nil
        }
    }
}

// MARK: - TourRoute (Übergabe an den Workout-Recorder, T3)

/// Eine Route, der beim Aufzeichnen gefolgt wird (graue Linie + Off-Route-Hinweis).
struct TourRoute {
    let name: String
    let segments: [[CLLocationCoordinate2D]]
    let distanceKm: Double?
    let activity: String        // "hiking" | "bicycle"
    /// Höhen je Segmentpunkt (parallel zu `segments`), Dauer und Höhenmeter —
    /// Grundlage der Routenführung in der Aufzeichnung (Phase 5)
    var elevations: [[Double?]] = []
    var elevationGain: Int? = nil
    var elevationLoss: Int? = nil
    var durationMin: Int? = nil
    /// Gesetzte Punkte (Start, Zwischenpunkte, Ziel) — für „nächster Punkt"
    var waypoints: [CLLocationCoordinate2D] = []
    /// Abbiegehinweise (Phase 5.3)
    var hints: [TurnHint] = []
    /// Segmente in Laufreihenfolge (sonst kein Fortschritt, nur Overlay)
    var ordered: Bool = true

    /// Vorausgewählte Aufnahme-Aktivität.
    var workoutActivity: WorkoutActivity {
        TourActivity(backendValue: activity).workoutActivity
    }
}

extension TourDetail {
    var asRoute: TourRoute {
        TourRoute(name: name, segments: segments, distanceKm: distanceKm, activity: activity,
                  elevations: elevations, elevationGain: elevationGain,
                  elevationLoss: elevationLoss, durationMin: durationMin,
                  waypoints: waypoints, hints: hints, ordered: ordered)
    }
}

/// Ergebnis des Routenplaners: die Route und je gesetztem Punkt dessen
/// Abstand zur Route in Metern (gross = Punkt liegt abseits der Wege).
struct PlannedRoute {
    let detail: TourDetail
    let offRouteM: [Int?]
}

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

/// Routenplaner: Der Punkt mit diesem Index (in der gesendeten Reihenfolge)
/// ist für die gewählte Aktivität nicht erreichbar.
struct UnreachableRoutePoint: Error {
    let index: Int
    /// Meldung des Servers, falls der Index zu keinem Punkt mehr passt.
    let message: String
}
