import Foundation

struct LibreError: LocalizedError {
    let code: Int
    let message: String
    var errorDescription: String? { message }
}
