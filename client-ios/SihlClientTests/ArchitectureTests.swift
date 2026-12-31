import XCTest

/// Architektur-Wächter: liest den Quellcode der App und prüft, dass die
/// Abhängigkeiten nur nach innen zeigen.
///
///     Views → ViewModels/UseCases → Ports ← Services/Networking
///                         alle → Models
///
/// - Modelle kennen weder Oberfläche noch Dienste.
/// - Dienste kennen weder Oberfläche noch ViewModels.
/// - ViewModels und Anwendungsfälle kennen keine Oberfläche und keine
///   konkreten Dienste — nur die Schnittstellen aus `Ports/`.
/// - Ansichten sprechen nur mit ViewModels und Anwendungsfällen.
/// - Konkrete Dienste verdrahtet einzig `App/CompositionRoot.swift`.
/// - Fachtypen stehen in `Models/`, Zustandsklassen in `ViewModels/`.
///
/// Kommentare zählen nicht. Läuft im Simulator, der das Dateisystem des
/// Macs sieht.
final class ArchitectureTests: XCTestCase {

    private enum Layer { case models, ports, services, application, views, other }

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
        if path.hasPrefix("Ports/") { return .ports }
        if path.hasSuffix("ViewModel.swift") || path.hasPrefix("ViewModels/")
            || path.hasPrefix("UseCases/") { return .application }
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
        for wanted in [Layer.models, .ports, .services, .application, .views] {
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

    /// Konkrete Dienste und Infrastruktur — ausserhalb der Dienst-Schicht
    /// und der Composition Root tabu. Nur Typnamen (Grossbuchstabe am
    /// Anfang); Variablen wie `prefService` sind erlaubt.
    private static let concrete = #"\b[A-Z]\w*(Service|Repository|Store|Client|Adapter|Scheduler)\b"#
        + #"|\b(RouteVoice|GPXFile|SavedStraps|PolarAuthSession|SessionCleanup|APIConfig"#
        + #"|BleHeartRateSource|SimulatedHeartRateSource|CoreLocationSource|SimulatedLocationSource"#
        + #"|URLSession|URLRequest|JSONSerialization"#
        + #"|CLLocationManager|MKLocalSearch\w*|CBCentralManager)\b"#

    func testAnwendungsschichtKenntKeineOberflaeche() {
        assertNone(hits(in: .application, #"^import SwiftUI\b|\bApp(Color|Spacing|Radius|Type)\b"#)
                   + hits(in: .ports, #"^import SwiftUI\b|\bApp(Color|Spacing|Radius|Type)\b"#),
                   "ViewModel, Anwendungsfall oder Schnittstelle hängt von der Oberfläche ab")
    }

    func testAnwendungsschichtKenntNurSchnittstellen() {
        assertNone(hits(in: .application, Self.concrete) + hits(in: .ports, Self.concrete),
                   "ViewModel, Anwendungsfall oder Schnittstelle nennt einen konkreten Dienst")
    }

    func testAnsichtenSprechenNurMitDerAnwendungsschicht() {
        assertNone(hits(in: .views, Self.concrete),
                   "Ansicht greift an ViewModel und Anwendungsfall vorbei auf einen Dienst zu")
    }

    /// Fachliche Datentypen gehören zu den Modellen: In der Dienst-Schicht
    /// stehen nur Dienste und ihre technischen Helfer.
    func testDiensteDeklarierenKeineFachtypen() {
        let allowed = #"\w*(Service|Repository|Store|Client|Adapter|Scheduler|Source)"#
            + "|GPXFile|StrapIdentity|SavedStraps|PolarAuthSession|RouteVoice"
            + "|DemoSavedRoutes|AuthToken|SessionCleanup|AnyCodable"
        let pattern = #"^(?:(?:private|fileprivate|final|nonisolated) )*(?:struct|enum|class|actor) (?!(?:"#
            + allowed + #")\b)\w+"#
        assertNone(hits(in: .services, pattern),
                   "Dienst-Datei deklariert einen Fachtyp — gehört nach Models/")
    }

    /// Beobachtbare Zustandsklassen gehören zu den ViewModels.
    func testAnsichtenEnthaltenKeineModellklassen() {
        assertNone(hits(in: .views, #"@Observable\b|\bObservableObject\b"#),
                   "Ansichts-Datei enthält eine Modellklasse — gehört nach ViewModels/")
    }

    func testNurDieCompositionRootVerdrahtet() {
        let found = hits(in: .application, #"Dependencies\.live\b"#) + hits(in: .views, #"\bDependencies\b"#)
        assertNone(found, "Abhängigkeiten ausserhalb der Composition Root verdrahtet")
    }
}
