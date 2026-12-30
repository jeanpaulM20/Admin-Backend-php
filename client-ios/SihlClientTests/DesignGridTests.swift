import XCTest
@testable import SihlClient

/// Raster-Wächter: liest den Quellcode der App und meldet Schriftgrössen und
/// Abstände ausserhalb der Skala des Designsystems (siehe `Config/Theme.swift`).
/// Läuft im Simulator, der das Dateisystem des Macs sieht.
final class DesignGridTests: XCTestCase {

    /// Bewusste Ausnahmen: Datei → erlaubte Sondergrössen.
    private let fontExceptions: [String: Set<Int>] = [
        // Mikro-Zähler im 10 pt hohen Kalenderpunkt
        "CalendarView.swift": [7],
    ]

    private var sources: [(name: String, text: String)] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SihlClient")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        return files.compactMap { url in
            (try? String(contentsOf: url, encoding: .utf8)).map { (url.lastPathComponent, $0) }
        }
    }

    /// Alle Treffer von `pattern` (erste Gruppe) mit Datei und Zeile.
    private func matches(_ pattern: String) -> [(file: String, line: Int, value: String)] {
        let regex = try! NSRegularExpression(pattern: pattern)
        var out: [(String, Int, String)] = []
        for (name, text) in sources {
            for (i, line) in text.components(separatedBy: "\n").enumerated() {
                let ns = line as NSString
                for m in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
                    out.append((name, i + 1, ns.substring(with: m.range(at: 1))))
                }
            }
        }
        return out
    }

    func testQuelltextWirdGefunden() {
        XCTAssertGreaterThan(sources.count, 30, "Quellordner SihlClient nicht gefunden")
    }

    func testSchriftgroessenLiegenAufDerSkala() {
        let allowed = Set((AppType.scale + AppType.display).map { Int($0) })
        let bad = matches(#"\.app\( *(\d+)"#).filter { hit in
            guard let n = Int(hit.value) else { return true }
            return !allowed.contains(n) && !(fontExceptions[hit.file]?.contains(n) ?? false)
        }
        XCTAssertTrue(bad.isEmpty, "Schriftgrösse ausserhalb der Skala: "
            + bad.map { "\($0.file):\($0.line) → \($0.value)" }.joined(separator: ", "))
    }

    func testKeineTextstileAusserhalbDerSkala() {
        let bad = matches(#"\.font\(\.(caption2|callout|title3)\b"#)
        XCTAssertTrue(bad.isEmpty, "Textstil ausserhalb der Skala: "
            + bad.map { "\($0.file):\($0.line) → .\($0.value)" }.joined(separator: ", "))
    }

    func testAbstaendeLiegenImRaster() {
        let hits = matches(#"\.padding\((?:(?:\.[a-zA-Z]+|\[[^\]]*\]), *)?-?(\d+(?:\.\d+)?)\)"#)
            + matches(#"\bspacing: *(\d+(?:\.\d+)?)"#)
        let bad = hits.filter { hit in
            guard let n = Int(hit.value) else { return true }   // Kommawerte
            return n % 2 != 0 || (n >= 16 && n % 4 != 0)
        }
        XCTAssertTrue(bad.isEmpty, "Abstand ausserhalb des Rasters: "
            + bad.map { "\($0.file):\($0.line) → \($0.value)" }.joined(separator: ", "))
    }
}
