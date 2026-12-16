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
}
