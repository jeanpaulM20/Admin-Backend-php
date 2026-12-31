import Foundation

struct LibreResult {
    let readings: [GlucoseReading]
    let fromCache: Bool
    let lastSync: Date?
    var error: String? = nil
    /// Zugang ungültig (401) oder abgemeldet → neu einloggen
    var needsReauth = false

    var latest: GlucoseReading? { readings.last }
}
