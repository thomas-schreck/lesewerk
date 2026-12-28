import Foundation
import MarkdownKit
import Testing

@testable import LesewerkCore

private let many = MarkdownDocument.maxBlockElements

/// One block each: a list, a list in a quote, a paragraph of images, a table.
private let hugeBlocks: [String] = {
    let list = String(repeating: "- a\n", count: many / 2 + 1)
    let quote = String(repeating: "> - a\n", count: many / 2 + 1)
    let images = String(repeating: "![a](b)\n", count: many + 1)
    let rows = String(repeating: "|a|b|\n", count: many / 2 + 1)
    return [list, quote, images, "|a|b|\n|-|-|\n" + rows]
}()

/// Limits on what is drawn at once, and running times of building the model
/// that do not grow with the square of the size.
@Suite struct ViewLimitTests {
    /// By index, so a failure does not print the whole source.
    @Test(arguments: 0 ..< 4)
    func hugeBlockBecomesText(index: Int) {
        let doc = MarkdownDocument.parse(hugeBlocks[index] + "\n# End\n")
        guard case .alert(.note, _)? = doc.blocks.first else { Issue.record("no note"); return }
        #expect(!doc.isPlain)
        #expect(doc.blocks.allSatisfy { $0.elementCount <= MarkdownDocument.maxBlockElements })
        let text = doc.blocks.dropFirst().dropLast()
        #expect(!text.isEmpty)
        #expect(text.allSatisfy { if case .plain(let s) = $0 { s.contains("a") } else { false } })
        #expect(doc.blocks.last == .heading(level: 1, [.text("End")]))
    }

    @Test func longListStaysList() {
        let doc = MarkdownDocument.parse(String(repeating: "- a\n", count: many / 2 - 1))
        guard case .list(_, let items)? = doc.blocks.first else { Issue.record("no list"); return }
        #expect(items.count == many / 2 - 1)
        #expect(doc.blocks.count == 1)
    }

    @Test func formulasPastTheLimitBecomeSource() {
        let limit = MarkdownDocument.maxBlockFormulas
        let doc = MarkdownDocument.parse(String(repeating: "$a$ ", count: limit + 1) + "\n\n$b$\n")
        guard case .paragraph(let inline)? = doc.blocks.first else { Issue.record("no paragraph"); return }
        #expect(inline.filter { $0 == .math("a", display: false) }.count == limit)
        #expect(inline.filter { $0 == .code("$a$") }.count == 1)
        // The next block is drawn on its own.
        #expect(doc.blocks.last == .paragraph([.math("b", display: false)]))
    }

    @Test func formulaBlocksCountForTheBlockAroundThem() {
        let limit = MarkdownDocument.maxBlockFormulas
        let quote = Node.quote(Array(repeating: .math("x"), count: limit + 1))
        let nodes = InlineEnricher(footnoteLabels: []).enrichTopLevel([quote, .math("y")])
        let expected: [Node] = Array(repeating: .math("x"), count: limit) + [.code(language: "math", text: "x")]
        #expect(nodes == [.quote(expected), .math("y")])
    }

    /// Every line copied the whole paragraph so far.
    @Test func longParagraphTextInLinearTime() {
        let line = Substring(String(repeating: "x", count: 80))
        var text = Text()
        for _ in 0 ..< 100_000 {
            text.append(fragment: .text(line))
            text.append(fragment: .softLineBreak)
        }
        let start = Date()
        let inline = convert(text, depth: 0)
        if HostileInputTests.checkTime { #expect(Date().timeIntervalSince(start) < 10) }
        #expect(inline.count == 1)
        #expect(inline.plainText.utf8.count == 100_000 * 81)
    }

    /// Every reference searched the list of all footnotes.
    @Test func manyFootnotesInLinearTime() {
        let count = 50_000
        let labels = (1 ... count).map { "n\($0)" }
        let references = labels + Array(repeating: "N\(count)", count: count)
        let inline = references.map { Span.text("[^\($0)]") }
        let enricher = InlineEnricher(footnoteLabels: labels)
        let start = Date()
        let enriched = enricher.enrich(inline)
        if HostileInputTests.checkTime { #expect(Date().timeIntervalSince(start) < 20) }
        #expect(enriched.first == .footnote(number: 1, label: "n1"))
        #expect(enriched.last == .footnote(number: count, label: "n\(count)"))
        #expect(enricher.referenced == labels)
    }

    @Test func memoryBudget() {
        let budget = MemoryBudget(limit: 100)
        var leases = [budget.lease(60), budget.lease(40)]
        #expect(leases.allSatisfy { $0 != nil })
        #expect(budget.lease(1) == nil)
        leases.removeFirst()
        #expect(budget.lease(61) == nil)
        #expect(budget.lease(60) != nil)
        #expect(budget.lease(-1) == nil)
        #expect(budget.lease(.max) == nil)
        withExtendedLifetime(leases) {}
    }
}
