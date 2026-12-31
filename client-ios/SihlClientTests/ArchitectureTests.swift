import XCTest

/// Architektur-Wächter: liest den Quellcode der App und prüft, dass die
/// Abhängigkeiten nur nach innen zeigen.
///
///     Views → ViewModels → Services/Networking → Models
///
/// - Modelle kennen weder Oberfläche noch Dienste.
/// - Dienste kennen weder Oberfläche noch ViewModels.
/// - ViewModels kennen keine Oberfläche.
/// - Ansichten greifen nicht an den Diensten vorbei aufs Netzwerk zu.
/// - Die Backend-Konfiguration liest nur die Netzwerkschicht.
///
/// Kommentare zählen nicht. Läuft im Simulator, der das Dateisystem des
/// Macs sieht.
final class ArchitectureTests: XCTestCase {

    private enum Layer { case models, services, viewModels, views, other }

    private struct Source {
        let path: String      // relativ zu SihlClient/
        let lines: [String]   // ohne Kommentare
    }

    private static let sources: [Source] = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SihlClient")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        return files.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let path = String(url.path.dropFirst(root.path.count + 1))
            let lines = text.components(separatedBy: "\n").map { line -> String in
                // Kommentar abschneiden; "://" in Adressen bleibt stehen
                guard let r = line.range(of: #"(?<!:)//.*$"#, options: .regularExpression) else { return line }
                return String(line[..<r.lowerBound])
            }
            return Source(path: path, lines: lines)
        }
    }()

    private func layer(of path: String) -> Layer {
        if path.hasPrefix("Views/") { return .views }
        if path.hasSuffix("ViewModel.swift") || path.hasPrefix("ViewModels/") { return .viewModels }
        if path.hasPrefix("Models/") || path.contains("/Models/") { return .models }
        if path.hasPrefix("Services/") || path.hasPrefix("Networking/")
            || path.hasPrefix("Auth/") || path.hasPrefix("Libre/") { return .services }
        return .other   // App (Composition Root) und Config
    }

    /// Zeilen der Schicht, auf die `pattern` passt, als „Datei:Zeile".
    private func hits(in wanted: Layer, _ pattern: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: pattern)
        var out: [String] = []
        for source in Self.sources where layer(of: source.path) == wanted {
            for (i, line) in source.lines.enumerated() {
                let range = NSRange(location: 0, length: (line as NSString).length)
                if regex.firstMatch(in: line, range: range) != nil { out.append("\(source.path):\(i + 1)") }
            }
        }
        return out
    }

    private func assertNone(_ found: [String], _ rule: String) {
        XCTAssertTrue(found.isEmpty, "\(rule): " + found.joined(separator: ", "))
    }

    func testQuelltextWirdGefunden() {
        XCTAssertGreaterThan(Self.sources.count, 30, "Quellordner SihlClient nicht gefunden")
        for wanted in [Layer.models, .services, .viewModels, .views] {
            XCTAssertFalse(Self.sources.filter { layer(of: $0.path) == wanted }.isEmpty)
        }
    }

    func testModelleKennenKeineOberflaeche() {
        assertNone(hits(in: .models, #"^import (SwiftUI|UIKit)\b|\bApp(Color|Spacing|Radius|Type)\b"#),
                   "Modell hängt von der Oberfläche ab")
    }

    func testModelleKennenKeineDienste() {
        assertNone(hits(in: .models, #"\b(APIClient|APIConfig|URLSession)\b|\w+(Service|ViewModel|Repository)\b"#),
                   "Modell hängt von Diensten oder ViewModels ab")
    }

    func testDiensteKennenKeineOberflaecheUndKeineViewModels() {
        assertNone(hits(in: .services, #"^import SwiftUI\b|\w+ViewModel\b|\bWorkoutRecorder\b|\bApp(Color|Spacing|Radius|Type)\b"#),
                   "Dienst hängt von Oberfläche oder ViewModel ab")
    }

    func testViewModelsKennenKeineOberflaeche() {
        assertNone(hits(in: .viewModels, #"^import (SwiftUI|UIKit)\b|\bApp(Color|Spacing|Radius|Type)\b"#),
                   "ViewModel hängt von der Oberfläche ab")
    }

    func testAnsichtenGreifenNichtDirektAufsNetzwerkZu() {
        assertNone(hits(in: .views, #"\b(APIClient|APIConfig|URLSession|URLRequest|JSONSerialization)\b"#),
                   "Ansicht greift am Dienst vorbei aufs Netzwerk zu")
    }

    func testBackendKonfigurationNurInDerNetzwerkschicht() {
        let found = hits(in: .viewModels, #"\bAPIConfig\b"#) + hits(in: .other, #"\bAPIConfig\."#)
            .filter { !$0.hasPrefix("Config/") }
        assertNone(found, "APIConfig ausserhalb der Netzwerkschicht gelesen")
    }
}
