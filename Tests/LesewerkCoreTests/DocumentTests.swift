import Foundation
import LesewerkCore
import Testing

@Suite struct DocumentTests {
    @Test func headingsAndParagraphs() {
        let doc = MarkdownDocument.parse("# Title\n\nSome *emphasis* and **strong** and `code`.\n")
        #expect(doc.blocks.count == 2)
        #expect(doc.blocks[0] == .heading(level: 1, [.text("Title")]))
        #expect(
            doc.blocks[1]
                == .paragraph([
                    .text("Some "), .emphasis([.text("emphasis")]), .text(" and "), .strong([.text("strong")]),
                    .text(" and "), .code("code"), .text("."),
                ]))
    }

    @Test func listsAndTasks() throws {
        let doc = MarkdownDocument.parse("- [x] done\n- [ ] open\n- plain\n\n3. three\n4. four\n")
        guard case .list(let tight, let items) = doc.blocks[0] else { Issue.record("no list"); return }
        #expect(tight)
        #expect(items.map(\.checked) == [true, false, nil])
        #expect(items[2].marker == "•")
        guard case .list(_, let ordered) = doc.blocks[1] else { Issue.record("no ordered list"); return }
        #expect(ordered.map(\.marker) == ["3.", "4."])
    }

    @Test func tableCellsMatchHeader() {
        let doc = MarkdownDocument.parse("| a | b | c |\n|:--|:-:|--:|\n| 1 | 2 |\n| 1 | 2 | 3 | 4 |\n")
        guard case .table(let table) = doc.blocks[0] else { Issue.record("no table"); return }
        #expect(table.alignments == [.leading, .center, .trailing])
        #expect(table.rows.allSatisfy { $0.count == 3 })
    }

    @Test func codeKeepsLanguageAndText() {
        let doc = MarkdownDocument.parse("```swift title\nlet x = 1\n```\n")
        #expect(doc.blocks[0] == .code(language: "swift", text: "let x = 1"))
    }

    @Test func strikethroughAndLinks() {
        let doc = MarkdownDocument.parse("~~old~~ [site](https://example.org) <mail@example.org>\n")
        #expect(
            doc.blocks[0]
                == .paragraph([
                    .strikethrough([.text("old")]), .text(" "),
                    .link([.text("site")], destination: "https://example.org"), .text(" "),
                    .link([.text("mail@example.org")], destination: "mailto:mail@example.org"),
                ]))
    }

    @Test func htmlStaysSource() {
        let doc = MarkdownDocument.parse("<script>alert(1)</script>\n\ntext <b>bold</b>\n")
        #expect(doc.blocks[0] == .html("<script>alert(1)</script>"))
        #expect(doc.blocks[1].plainText == "text <b>bold</b>")
    }

    @Test func imagesAreNotLoadedButDescribed() {
        let doc = MarkdownDocument.parse("![a cat](https://tracker.example/pixel.png)\n")
        #expect(doc.blocks[0] == .paragraph([.image(alt: "a cat", source: "https://tracker.example/pixel.png")]))
    }

    @Test func tooLargeIsRefused() {
        let data = Data(count: MarkdownDocument.maxBytes + 1)
        #expect(throws: MarkdownDocument.LoadError.tooLarge(bytes: MarkdownDocument.maxBytes + 1)) {
            try MarkdownDocument.load(data)
        }
    }

    @Test func invalidUTF8IsReplaced() throws {
        let doc = try MarkdownDocument.load(Data([0x23, 0x20, 0xFF, 0xFE, 0x41]))
        #expect(doc.blocks[0] == .heading(level: 1, [.text("\u{FFFD}\u{FFFD}A")]))
    }
}
