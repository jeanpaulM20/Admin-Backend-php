import Foundation
import CoreLocation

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

/// Routenplaner: Der Punkt mit diesem Index (in der gesendeten Reihenfolge)
/// ist für die gewählte Aktivität nicht erreichbar.
struct UnreachableRoutePoint: Error {
    let index: Int
    /// Meldung des Servers, falls der Index zu keinem Punkt mehr passt.
    let message: String
}
