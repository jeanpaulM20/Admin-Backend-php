import Foundation

/// Fehler-Typ analog zur Flutter `ApiException`.
struct APIError: LocalizedError {
    let statusCode: Int
    let message: String
    /// Roh-Antwort des Servers — für Aufrufer, die Zusatzfelder der
    /// Fehlerantwort brauchen (z. B. `pointIndex` beim Routenplaner).
    var body: Data? = nil

    var errorDescription: String? { message }
}
