import LesewerkCore
import Testing

@Suite struct SearchTests {
    @Test func findsTopLevelBlocks() {
        let doc = MarkdownDocument.parse("# Intro\n\nalpha\n\n> Beta in a quote\n\n- gamma\n- BETA\n")
        #expect(matchingBlocks(in: doc, query: "beta") == [2, 3])
        #expect(matchingBlocks(in: doc, query: "") == [])
        #expect(matchingBlocks(in: doc, query: "zzz") == [])
    }

    @Test func ignoresCaseAndDiacritics() {
        let doc = MarkdownDocument.parse("Über Größe\n")
        #expect(matchingBlocks(in: doc, query: "uber") == [0])
    }

    @Test func githubAnchors() {
        let doc = MarkdownDocument.parse("# Getting Started!\n\n## API: `load()`\n\n# Getting Started\n")
        let anchors = headingAnchors(in: doc)
        #expect(anchors["getting-started"] == 0)
        #expect(anchors["api-load"] == 1)
        #expect(anchors["getting-started-1"] == 2)
    }

    @Test func outlineListsTopLevelHeadings() {
        let doc = MarkdownDocument.parse("# A\n\ntext\n\n> # quoted\n\n## B *c*\n")
        #expect(outline(of: doc).map { "\($0.index) \($0.level) \($0.title)" } == ["0 1 A", "3 2 B c"])
    }

    @Test func stepping() {
        let headings = [2, 5, 9]
        #expect(step(in: headings, from: 0, by: 1) == 2)
        #expect(step(in: headings, from: 2, by: 1) == 5)
        #expect(step(in: headings, from: 2, by: 5) == 9)
        #expect(step(in: headings, from: 9, by: 1) == nil)
        #expect(step(in: headings, from: 6, by: -1) == 5)
        #expect(step(in: headings, from: 6, by: -9) == 2)
        #expect(step(in: headings, from: 2, by: -1) == nil)
        #expect(step(in: [], from: 0, by: 1) == nil)
    }
}
