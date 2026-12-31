import Foundation

/// Anwendungsfälle eines Trainingsplans: Plan, Bewertungen, Kommentare,
/// Live-Aktualisierung.
@MainActor
struct TrainingPlanUseCases {
    private let deps: Dependencies

    init(deps: Dependencies? = nil) { self.deps = deps ?? .current }

    func plan(_ id: Int) async throws -> ClientTrainingPlan {
        try await deps.trainingPlans.getPlan(id)
    }

    func commentCounts(planId: Int) async throws -> [String: Int] {
        try await deps.trainingPlans.getCommentCounts(planId: planId)
    }

    func toggleLike(planId: Int, exerciseKey: String, type: String) async throws -> [String: String] {
        try await deps.trainingPlans.toggleLike(planId: planId, exerciseKey: exerciseKey, type: type)
    }

    func comments(planId: Int, exerciseKey: String?) async throws -> [[String: Any]] {
        try await deps.trainingPlans.getComments(planId: planId, exerciseKey: exerciseKey)
    }

    func sendComment(planId: Int, text: String, exerciseKey: String?) async throws {
        try await deps.trainingPlans.sendComment(planId: planId, text: text, exerciseKey: exerciseKey)
    }

    func deleteComment(commentId: Int) async throws {
        try await deps.trainingPlans.deleteComment(commentId: commentId)
    }

    /// Live-Ereignisse des Kunden-Kanals; endet mit dem aufrufenden Task.
    func events(clientId: String, token: String) -> AsyncStream<String> {
        deps.events.events(channel: "client_\(clientId)", token: token)
    }
}
