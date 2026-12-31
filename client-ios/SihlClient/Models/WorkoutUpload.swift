import Foundation

/// Ein aufgezeichnetes Training, wie es ans Backend geht — auch die Form,
/// in der es offline in der Warteschlange liegt.
struct WorkoutPayload: Codable {
    let clientId: String
    let trainingType: String
    let startedAt: Date
    let duration: String
    let samples: [HrSample]
    var track: [TrackPoint]? = nil
    var distanceMeters: Double? = nil
    var elevationGain: Double? = nil
    /// Optionales Trainingsfoto: Dateiname der beigelegten JPEG in der
    /// Warteschlange. So überlebt das Foto Offline-Speicherung und App-Kill.
    var photoFile: String? = nil
    /// Idempotenz-Schlüssel (UUID der Aufzeichnung): Backend legt bei
    /// erneutem Upload kein zweites Training an, sondern liefert die id.
    var clientRecordingId: String? = nil
    /// Fehlversuche beim Nachreichen — nach `maxAttempts` wird verworfen,
    /// sonst würde ein dauerhaft abgelehnter Eintrag bei jedem Start erneut
    /// hochgeladen (MB-Payloads, für immer).
    var attempts: Int = 0
}

/// Warum ein Upload scheiterte — entscheidet über Nachreichen oder Ablehnen.
enum WorkoutUploadFailure: Equatable {
    /// Kein Netz, Timeout, Server 5xx/408/429, unlesbare Antwort
    case transient
    /// 401: Token abgelaufen — nach erneutem Login nachreichen
    case sessionExpired
    /// 403: kein Zugriff auf dieses Konto (Server prüft Mandant)
    case forbidden
    /// Übrige 4xx bzw. inhaltliche Ablehnung — erneutes Senden hilft nicht
    case rejected(String)
}
