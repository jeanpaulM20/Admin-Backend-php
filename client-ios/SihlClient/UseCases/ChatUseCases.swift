import Foundation

/// Anwendungsfälle des Chats: Nachrichten, Anhänge und Live-Ereignisse.
@MainActor
struct ChatUseCases {
    private let deps: Dependencies

    init(deps: Dependencies? = nil) { self.deps = deps ?? .current }

    func messages(clientId: String, trainerId: String) async throws -> [ChatMessage] {
        try await deps.chat.getMessages(clientId: clientId, trainerId: trainerId)
    }

    func send(clientId: String, trainerId: String, text: String) async throws -> ChatMessage? {
        try await deps.chat.sendMessage(clientId: clientId, trainerId: trainerId, text: text)
    }

    /// Trainings des Kunden als Rohdaten — zum Anhängen und für die Vorschau.
    func reviews(clientId: String) async throws -> [[String: Any]] {
        try await deps.chat.getReviews(clientId: clientId)
    }

    func performanceTests(clientId: String) async throws -> [PerformanceTestEntry] {
        try await deps.chat.getPerformanceTests(clientId: clientId)
    }

    func profileMetrics(clientId: String) async throws -> [String: Any] {
        try await deps.profile.getProfileMetrics(clientId: clientId)
    }

    /// Live-Ereignisse des Kunden-Kanals; endet mit dem aufrufenden Task.
    func events(clientId: String, token: String) -> AsyncStream<String> {
        deps.events.events(channel: "client_\(clientId)", token: token)
    }
}
