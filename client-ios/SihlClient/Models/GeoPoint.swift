import Foundation

/// Ein Punkt der GPS-Route (Detail-Ansicht: Karte + Höhenprofil).
struct GeoPoint {
    let lat: Double
    let lon: Double
    let ele: Double?

    init?(json: [String: Any]) {
        guard let lat = Double("\(json["lat"] ?? "")"), lat.isFinite, (-90...90).contains(lat),
              let lon = Double("\(json["lon"] ?? "")"), lon.isFinite, (-180...180).contains(lon)
        else { return nil }
        self.lat = lat
        self.lon = lon
        self.ele = Double("\(json["ele"] ?? "")").flatMap { $0.isFinite && (-500...9000).contains($0) ? $0 : nil }
    }
}
