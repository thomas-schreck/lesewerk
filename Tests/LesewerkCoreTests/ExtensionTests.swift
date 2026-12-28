import Foundation
import LesewerkCore
import Testing

/// Syntax beyond the parser: front matter, footnotes, bare URLs, alerts (#2).
@Suite struct ExtensionTests {
    @Test func frontMatterIsHidden() {
        let doc = MarkdownDocument.parse("---\ntitle: Notes\ntags: [a, b]\n---\n\n# Heading\n")
        #expect(doc.blocks == [.heading(level: 1, [.text("Heading")])])
    }

    /// "\r\n" is one Character in Swift; front matter and footnotes of files
    /// from Windows were not found.
    @Test func windowsLineEnds() {
        let source = "---\ntitle: Notes\n---\n\nText[^1]\n\n[^1]: Note\n    more\n\n```\na\nb\n```\n"
        let doc = MarkdownDocument.parse(source.replacingOccurrences(of: "\n", with: "\r\n"))
        #expect(
            Array(doc.blocks.dropLast()) == [
                .paragraph([.text("Text"), .footnote(number: 1, label: "1")]), .code(language: nil, text: "a\nb"),
            ])
        guard case .footnotes(let notes)? = doc.blocks.last else { Issue.record("no footnotes"); return }
        #expect(notes.map(\.blocks) == [[.paragraph([.text("Note more")])]])
        #expect(doc == MarkdownDocument.parse(source))
    }

    @Test func leadingRuleIsNotFrontMatter() {
        let doc = MarkdownDocument.parse("---\n\nJust text\n\n---\n")
        #expect(doc.blocks.first == .rule)
        #expect(doc.blocks.count == 3)
    }

    @Test func unclosedFrontMatterStays() {
        let doc = MarkdownDocument.parse("---\ntitle: x\n\ntext\n")
        #expect(doc.blocks.first == .rule)
    }

    @Test func footnotesAreNumberedByFirstReference() {
        let doc = MarkdownDocument.parse("B[^b] then A[^a] and B[^B] again.\n\n[^a]: Alpha\n[^b]: Beta with *words*\n    continued\n")
        #expect(
            doc.blocks[0]
                == .paragraph([
                    .text("B"), .footnote(number: 1, label: "b"), .text(" then A"), .footnote(number: 2, label: "a"),
                    .text(" and B"), .footnote(number: 1, label: "b"), .text(" again."),
                ]))
        guard case .footnotes(let notes) = doc.blocks.last else { Issue.record("no footnotes"); return }
        #expect(notes.map(\.number) == [1, 2])
        #expect(notes[0].blocks == [.paragraph([.text("Beta with "), .emphasis([.text("words")]), .text(" continued")])])
        #expect(headingAnchors(in: doc)["fn-a"] == doc.blocks.count - 1)
    }

    @Test func undefinedAndCodeFootnotesStayLiteral() {
        let doc = MarkdownDocument.parse("x[^nope] `[^1]`\n\n```\n[^1]: not a definition\n```\n\n[^1]: unused\n")
        #expect(doc.blocks[0] == .paragraph([.text("x[^nope] "), .code("[^1]")]))
        #expect(doc.blocks[1] == .code(language: nil, text: "[^1]: not a definition"))
        #expect(doc.blocks.count == 2)  // unused footnotes are not listed
    }

    @Test func bareURLsBecomeLinks() {
        let doc = MarkdownDocument.parse("See https://example.org/a?b=1. Or www.example.com, mail me@example.org!\n")
        #expect(
            doc.blocks[0]
                == .paragraph([
                    .text("See "), .link([.text("https://example.org/a?b=1")], destination: "https://example.org/a?b=1"),
                    .text(". Or "), .link([.text("www.example.com")], destination: "http://www.example.com"),
                    .text(", mail "), .link([.text("me@example.org")], destination: "mailto:me@example.org"), .text("!"),
                ]))
    }

    @Test func urlParenthesesAndExistingLinks() {
        let doc = MarkdownDocument.parse("(see https://en.wikipedia.org/wiki/Foo_(bar)) [https://a.org](https://b.org) `https://c.org`\n")
        #expect(
            doc.blocks[0]
                == .paragraph([
                    .text("(see "),
                    .link([.text("https://en.wikipedia.org/wiki/Foo_(bar)")], destination: "https://en.wikipedia.org/wiki/Foo_(bar)"),
                    .text(") "), .link([.text("https://a.org")], destination: "https://b.org"), .text(" "), .code("https://c.org"),
                ]))
    }

    @Test(arguments: AlertKind.allCases)
    func alerts(kind: AlertKind) {
        let doc = MarkdownDocument.parse("> [!\(kind.rawValue.uppercased())]\n> Body **bold**\n")
        #expect(doc.blocks == [.alert(kind, [.paragraph([.text("Body "), .strong([.text("bold")])])])])
    }

    @Test func alertMarkerMustBeAloneOnItsLine() {
        let doc = MarkdownDocument.parse("> [!NOTE] inline text\n\n> [!UNKNOWN]\n> x\n")
        guard case .quote = doc.blocks[0], case .quote = doc.blocks[1] else {
            Issue.record("expected plain quotes: \(doc.blocks)")
            return
        }
    }
}
