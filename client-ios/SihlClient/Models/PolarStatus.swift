import Foundation

/// Status der Polar-Verbindung, wie `GET api/client/polar/status` ihn liefert.
struct PolarStatus {
    /// false = Polar ist auf dem Server nicht eingerichtet
    let available: Bool
    let connected: Bool
    let connectUrl: String?
    let lastSyncAt: Date?

    init(available: Bool, connected: Bool, connectUrl: String?, lastSyncAt: Date?) {
        self.available  = available
        self.connected  = connected
        self.connectUrl = connectUrl
        self.lastSyncAt = lastSyncAt
    }

    init(json: [String: Any]) {
        // Ältere Server kennen `available` nicht — dann wie bisher annehmen
        available  = (json["available"] as? Bool) ?? true
        connected  = json["connected"] as? Bool == true
        connectUrl = json["connectUrl"] as? String
        lastSyncAt = (json["lastSyncAt"] as? String).flatMap(Self.parseDate)
    }

    private static func parseDate(_ s: String) -> Date? {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
