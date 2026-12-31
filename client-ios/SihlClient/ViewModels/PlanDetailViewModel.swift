import Foundation
import Observation

/// Plan-Detail ViewModel — lokal pro Screen-Instanz (nicht per Environment).
@MainActor @Observable
final class PlanDetailViewModel {
    var isLoading   = false
    var error: String?
    var plan:  ClientTrainingPlan?
    var likes: [String: String]   = [:]
    var commentCounts: [String: Int] = [:]

    private let planId:  Int
    private let service = TrainingPlanUseCases()

    init(planId: Int) { self.planId = planId }

    func load() async {
        isLoading = plan == nil; error = nil
        do {
            let p = try await service.plan(planId)
            likes = p.clientLikes
            await loadCommentCounts()
            plan      = p
            isLoading = false
        } catch let e as APIError {
            error = e.message; isLoading = false
        } catch {
            self.error = "Plan konnte nicht geladen werden"; isLoading = false
        }
    }

    func loadCommentCounts() async {
        guard planId > 0 else { return }
        if let counts = try? await service.commentCounts(planId: planId) {
            commentCounts = counts
        }
    }

    func toggleLike(exerciseKey: String, type: String) async {
        // Optimistic
        let prev = likes
        if likes[exerciseKey] == type { likes.removeValue(forKey: exerciseKey) }
        else { likes[exerciseKey] = type }
        do {
            let updated = try await service.toggleLike(
                planId: planId, exerciseKey: exerciseKey, type: type)
            likes = updated
        } catch {
            likes = prev // rollback
        }
    }
}
