import Foundation

/// Pendant zu `CreditsProvider` — lädt Lektionen-Guthaben und -Pakete (Training vor Ort).
@MainActor @Observable final class CreditsViewModel {
    private let service: any CreditsPort

    init(credits: (any CreditsPort)? = nil) {
        self.service = credits ?? Dependencies.current.credits
    }

    var credits:  [ClientCredit]  = []
    var packages: [CreditPackage] = []
    var isLoading = false
    var error: String?

    /// Summe der aktuell verfügbaren Lektionen über alle Pakete.
    var activeCredits: Int {
        credits.filter(\.isActive).reduce(0) { $0 + $1.remaining }
    }

    /// Anzahl aktiver Pakete
    var activePackCount: Int { credits.filter(\.isActive).count }

    func fetch(clientId: String) async {
        isLoading = true
        error     = nil
        do {
            async let creds = service.listClientCredits(clientId: clientId)
            async let pkgs  = service.listPackages()
            (credits, packages) = try await (creds, pkgs)
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}
