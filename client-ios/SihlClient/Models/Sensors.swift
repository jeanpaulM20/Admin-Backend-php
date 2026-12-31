import Foundation
import CoreLocation

/// Ein Herzfrequenz-Sample (1 Hz vom Gurt).
struct HrSample: Codable {
    let t: Date
    let bpm: Int
}

enum HeartRateSourceState: Equatable {
    case idle
    case scanning
    case connecting
    case connected(String)     // Gerätename
    case disconnected          // Verbindung verloren (Reconnect läuft)
    case bluetoothOff
    case unauthorized
    /// Kein Sensor gespeichert — ohne Puls aufzeichnen (nie fremd verbinden)
    case noSavedStrap

    var label: String {
        switch self {
        case .idle:              return "Nicht verbunden"
        case .scanning:          return "Suche Gurt…"
        case .connecting:        return "Verbinde…"
        case .connected(let n):  return n
        case .disconnected:      return "Verbindung verloren — verbinde neu…"
        case .bluetoothOff:      return "Bluetooth ist ausgeschaltet"
        case .unauthorized:      return "Kein Bluetooth-Zugriff (Einstellungen)"
        case .noSavedStrap:      return "Kein Sensor gespeichert — in Profil → Sensoren hinzufügen"
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

/// In der Sensor-Suche gefundener Gurt.
struct DiscoveredStrap: Identifiable, Equatable {
    let id: UUID
    let name: String
    /// Signalstärke in dBm (näher an 0 = stärker)
    var rssi: Int

    /// Grobe Stufe 1…3 für die Anzeige.
    var signalLevel: Int { rssi >= -60 ? 3 : rssi >= -75 ? 2 : 1 }
    var sensorId: String { StrapIdentity.sensorId(name: name, serial: nil, uuid: id) }
    var model: String { StrapIdentity.model(name: name) }
    var signalLabel: String { ["schwach", "mittel", "stark"][signalLevel - 1] }
}

/// Gespeicherter (vom Nutzer hinzugefügter) Herzfrequenz-Sensor.
struct SavedStrap: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    /// Zuletzt verbunden — der jüngste wird beim Training zuerst versucht
    var lastUsed: Date?
    /// Seriennummer aus dem BLE-Dienst „Geräteinformation" (0x180A/0x2A25),
    /// beim ersten Verbinden gelesen
    var serial: String? = nil

    /// Sensor-ID wie auf dem Gurt (Polar: Geräte-ID im Namen), sonst Serien-
    /// nummer, zuletzt die Kurzform der iOS-Kennung
    var sensorId: String { StrapIdentity.sensorId(name: name, serial: serial, uuid: id) }
    /// Name ohne angehängte Geräte-ID („Polar H10")
    var model: String { StrapIdentity.model(name: name) }
}

/// Ein gefilterter GPS-Punkt der Aufzeichnung.
struct TrackPoint: Codable {
    let t:   Date
    let lat: Double
    let lon: Double
    let ele: Double?
    let acc: Double?
}

enum LocationSourceState: Equatable {
    case idle
    case requesting          // Berechtigung angefragt
    case active(accuracy: Double?)   // liefert Punkte (letzte Genauigkeit in m)
    case denied

    var label: String {
        switch self {
        case .idle:       return "GPS aus"
        case .requesting: return "Warte auf GPS-Freigabe…"
        case .active(let a):
            if let a { return "GPS aktiv (±\(Int(a)) m)" }
            return "GPS aktiv"
        case .denied:     return "Kein Standort-Zugriff (Einstellungen)"
        }
    }

    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}
