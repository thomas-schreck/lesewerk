import Foundation
import LesewerkCore
import MarkdownKit
import Testing

/// Inputs built to break a Markdown viewer: extreme nesting (stack overflow
/// in recursive code), pathological delimiter runs (quadratic time) and
/// combinations. Each must parse, stay within the depth limits and keep its
/// text.
@Suite struct HostileInputTests {
    /// Speed assertions are skipped under sanitizers, which slow code down
    /// several times.
    static let checkTime = ProcessInfo.processInfo.environment["LESEWERK_SANITIZER"] == nil

    @Test(arguments: [1_000, 100_000])
    func deeplyNestedQuotes(depth: Int) {
        let doc = timed { MarkdownDocument.parse(String(repeating: ">", count: depth) + " deep\n") }
        #expect(maxDepth(doc.blocks) <= MarkdownDocument.maxBlockDepth + 1)
        #expect(doc.blocks.map(\.plainText).joined().contains("deep"))
    }

    @Test func deeplyNestedLists() {
        let source = (0 ..< 2_000).map { String(repeating: "  ", count: $0) + "- item\($0)" }.joined(separator: "\n")
        let doc = timed(limit: 20) { MarkdownDocument.parse(source) }
        #expect(maxDepth(doc.blocks) <= MarkdownDocument.maxBlockDepth + 1)
        #expect(doc.blocks.map(\.plainText).joined().contains("item1999"))
    }

    @Test func deeplyNestedEmphasis() {
        let n = 20_000
        let source = String(repeating: "*_", count: n) + "x" + String(repeating: "_*", count: n)
        let doc = timed { MarkdownDocument.parse(source) }
        #expect(maxInlineDepth(doc.blocks) <= MarkdownDocument.maxInlineDepth + 1)
        #expect(doc.blocks[0].plainText.contains("x"))
    }

    @Test func deeplyNestedLinks() {
        let n = 20_000
        let source = String(repeating: "[", count: n) + "x" + String(repeating: "](u)", count: n)
        let doc = timed { MarkdownDocument.parse(source) }
        #expect(maxInlineDepth(doc.blocks) <= MarkdownDocument.maxInlineDepth + 1)
    }

    /// Patterns the parser handled in quadratic time (security review,
    /// issue #25): 80,000 characters of `[a](` took 99 s. Linear, 256 KiB take
    /// about 1.5 s in a debug build.
    @Test(arguments: ["[a](", "[a](x (", "[a](<", "![a](", "[a](x \"", "$$a$$ ", "$a$ "])
    func parserStaysLinear(unit: String) {
        let source = String(repeating: unit, count: (256 << 10) / unit.utf8.count)
        // Linear: under 2 s locally, up to 7 s on a busy CI runner (debug).
        // Quadratic, `[a](` took 99 s on a smaller input in release.
        timed(limit: 30) { _ = MathMarkdownParser.standard.parse(source) }
    }

    /// 12 KiB whose missing cells would make a table of 9 million cells.
    @Test func wideTableWithShortRowsIsLimited() {
        let columns = 3_000
        let source =
            String(repeating: "|a", count: columns) + "|\n" + String(repeating: "|-", count: columns) + "|\n"
            + String(repeating: "|x\n", count: columns)
        let parsed = timed { MathMarkdownParser.standard.parse(source) }
        guard case .document(let blocks) = parsed, case .table(_, _, let rows)? = blocks.first else {
            Issue.record("expected a table")
            return
        }
        #expect(!rows.isEmpty)
        #expect(rows.count * columns <= TableParser.maxPaddedCells + 2 * columns)
    }

    @Test func manyUnmatchedDelimiters() {
        timed { _ = MarkdownDocument.parse(String(repeating: "*a_b`c[d~", count: 50_000)) }
    }

    @Test(arguments: ["$", "$$", "$a", "a$ ", "$$\n", "\\$"])
    func manyDollarSigns(unit: String) {
        timed { _ = MarkdownDocument.parse(String(repeating: unit, count: 50_000)) }
    }

    /// Every line of a long paragraph used to copy the whole paragraph in the
    /// parsers that save and restore state (math blocks, tables): quadratic.
    @Test(arguments: ["text\n", "| a\n", "$$ a\n", "[a\n"])
    func longParagraph(line: String) {
        timed { _ = MarkdownDocument.parse(String(repeating: line, count: 100_000)) }
    }

    @Test func unclosedFormulaBlock() {
        let doc = timed { MarkdownDocument.parse("$$\n" + String(repeating: "x^{2}\n", count: 100_000)) }
        #expect(!doc.blocks.isEmpty)
    }

    @Test func quotesInsideListsInsideQuotes() {
        let source = (0 ..< 500).map { String(repeating: "> - ", count: $0 % 60) + "x" }.joined(separator: "\n")
        let doc = timed { MarkdownDocument.parse(source) }
        #expect(maxDepth(doc.blocks) <= MarkdownDocument.maxBlockDepth + 1)
    }

    @Test func hugeTable() {
        let header = "|" + String(repeating: " a |", count: 1_000) + "\n|" + String(repeating: "---|", count: 1_000) + "\n"
        let source = header + String(repeating: "| x |\n", count: 1_000)
        let parsed = timed { MathMarkdownParser.standard.parse(source) }
        guard case .document(let blocks) = parsed, case .table(_, _, let rows)? = blocks.first else {
            Issue.record("no table")
            return
        }
        #expect(rows.allSatisfy { $0.count == 1_000 })
        // 100,000 cells are too many views; the document shows the text.
        let doc = timed { MarkdownDocument.parse(source) }
        #expect(!doc.blocks.contains { if case .table = $0 { true } else { false } })
    }

    @discardableResult
    private func timed<T>(limit: Double = 10, _ body: () -> T) -> T {
        let start = Date()
        let result = body()
        if Self.checkTime { #expect(Date().timeIntervalSince(start) < limit) }
        return result
    }
}

func maxDepth(_ nodes: [Node]) -> Int {
    nodes.map { node -> Int in
        switch node {
        case .quote(let n), .alert(_, let n): 1 + maxDepth(n)
        case .footnotes(let notes): 1 + (notes.map { maxDepth($0.blocks) }.max() ?? 0)
        case .list(_, let items): 1 + (items.map { maxDepth($0.blocks) }.max() ?? 0)
        case .definitions(let defs): 1 + (defs.map { maxDepth($0.descriptions) }.max() ?? 0)
        default: 1
        }
    }.max() ?? 0
}

func maxInlineDepth(_ nodes: [Node]) -> Int {
    func depth(_ inline: Inline) -> Int {
        inline.map { span -> Int in
            switch span {
            case .emphasis(let i), .strong(let i), .strikethrough(let i), .underline(let i), .link(let i, _): 1 + depth(i)
            default: 1
            }
        }.max() ?? 0
    }
    return nodes.map { node -> Int in
        switch node {
        case .heading(_, let i), .paragraph(let i): depth(i)
        case .quote(let n), .alert(_, let n): maxInlineDepth(n)
        case .footnotes(let notes): notes.map { maxInlineDepth($0.blocks) }.max() ?? 0
        case .list(_, let items): items.map { maxInlineDepth($0.blocks) }.max() ?? 0
        case .table(let t): ([t.header] + t.rows).flatMap { $0 }.map(depth).max() ?? 0
        case .definitions(let defs): defs.map { max(depth($0.term), maxInlineDepth($0.descriptions)) }.max() ?? 0
        default: 0
        }
    }.max() ?? 0
}
