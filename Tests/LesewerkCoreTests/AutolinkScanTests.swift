import Foundation
import Testing

@testable import LesewerkCore

/// Bare addresses and URLs in linear time (security review, issue #24): the
/// e-mail part of the old pattern took 68 s for 80,000 characters without
/// white space.
@Suite struct AutolinkScanTests {
    static let checkTime = ProcessInfo.processInfo.environment["LESEWERK_SANITIZER"] == nil

    /// The scanner finds exactly what the old pattern found.
    @Test func scannerMatchesThePattern() throws {
        let pattern = try NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#)
        let alphabet = Array("ab Z9.-_%+@@..x c")
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 3_000 {
            let text = String((0 ..< Int.random(in: 0 ... 30, using: &generator)).map { _ in alphabet.randomElement(using: &generator)! })
            let ns = text as NSString
            let expected = pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range)
            var scanner = EmailScanner(ns)
            var found: [NSRange] = []
            var from = 0
            while let r = scanner.next(from: from) {
                found.append(r)
                from = r.location + r.length
            }
            #expect(found == expected, "\(text)")
        }
    }

    @Test(arguments: ["a", "a.", "a@", "x@a.", "-", "www.", "http://a/", ")", "a@b.cc "])
    func linearWithoutWhiteSpace(unit: String) {
        let source = (unit == ")" ? "http://x/" : "") + String(repeating: unit, count: (256 << 10) / unit.utf8.count)
        let start = Date()
        _ = MarkdownDocument.parse(source)
        // Linear takes well under a second; the old pattern took 68 s. 30 s
        // leaves room for a busy CI runner (6.1 s seen in a debug build).
        if Self.checkTime { #expect(Date().timeIntervalSince(start) < 30) }
    }

    @Test func addressesAndURLsAsBefore() {
        let doc = MarkdownDocument.parse("a@b.cc, www.x.org and x.y+z@sub.example.com9 or a@b.c or [^n] http://e.org/a)\n")
        guard case .paragraph(let inline) = doc.blocks.first else { Issue.record("no paragraph"); return }
        let links = inline.compactMap { span -> String? in
            if case .link(_, let destination) = span { return destination }
            return nil
        }
        #expect(links == ["mailto:a@b.cc", "http://www.x.org", "mailto:x.y+z@sub.example.com", "http://e.org/a"])
    }
}
