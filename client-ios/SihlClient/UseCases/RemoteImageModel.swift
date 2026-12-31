import Foundation
import UIKit

/// Lädt Token-geschützte Bilder (Übungsbilder) für die Oberfläche.
@MainActor
struct RemoteImages {
    private let deps: Dependencies

    init(deps: Dependencies? = nil) { self.deps = deps ?? .current }

    func exerciseImageURL(exerciseId: Int) -> String {
        deps.images.exerciseImageURL(exerciseId: exerciseId)
    }

    /// Bereits geladenes Bild, ohne zu warten — für flackerfreies Zeichnen.
    func cached(_ url: String, maxPixel: Int? = nil) -> UIImage? {
        deps.images.cached(url, maxPixel: maxPixel)
    }

    func image(for url: String, token: String?, maxPixel: Int? = nil) async -> UIImage? {
        await deps.images.image(for: url, token: token, maxPixel: maxPixel)
    }
}
