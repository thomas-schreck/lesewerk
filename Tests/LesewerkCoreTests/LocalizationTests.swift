import Foundation
import LesewerkCore
import Testing

/// Every `L("…")` literal in the sources has a German translation, and every
/// translation is used.
@Suite struct LocalizationTests {
    static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources")

    static func usedKeys() throws -> Set<String> {
        var keys = Set<String>()
        let pattern = try NSRegularExpression(pattern: #"\bL\(\s*"((?:[^"\\]|\\.)*)""#)
        for dir in ["LesewerkCore", "LesewerkRender", "LesewerkApp", "LesewerkQuickLook"] {
            let folder = sources.appendingPathComponent(dir)
            for file in try FileManager.default.contentsOfDirectory(atPath: folder.path) where file.hasSuffix(".swift") {
                let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
                for m in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    keys.insert(String(text[Range(m.range(at: 1), in: text)!]))
                }
            }
        }
        return keys
    }

    @Test func everyKeyIsTranslatedAndUsed() throws {
        let used = try Self.usedKeys()
        #expect(!used.isEmpty)
        #expect(used.subtracting(germanTranslations.keys).sorted() == [])
        #expect(Set(germanTranslations.keys).subtracting(used).sorted() == [])
    }

    @Test func formatSpecifiersMatch() {
        let spec = try! NSRegularExpression(pattern: "%(ld|@)")
        func specs(_ s: String) -> [String] {
            spec.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { (s as NSString).substring(with: $0.range) }
        }
        for (key, value) in germanTranslations {
            #expect(specs(key) == specs(value), "\(key)")
        }
    }
}
