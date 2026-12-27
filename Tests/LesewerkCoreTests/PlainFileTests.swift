import Foundation
import LesewerkCore
import Testing

@Suite struct PlainFileTests {
    private func text(_ doc: MarkdownDocument) -> String { doc.blocks.map(\.plainText).joined(separator: "\n") }

    @Test func linesAndMarkupStayAsWritten() {
        let source = "# no heading\n\n\n- one\n  * two\n    three  \n<b>&amp;</b>"
        let doc = MarkdownDocument.parsePlain(source + "\n")
        #expect(doc.isPlain)
        #expect(doc.blocks == [.plain(source)])
        #expect(headingAnchors(in: doc).isEmpty)
    }

    @Test func longFilesSplitWithoutLosingLines() {
        let source = (1 ... 1000).map { $0 % 7 == 0 ? "" : "line \($0)" }.joined(separator: "\n")
        let doc = MarkdownDocument.parsePlain(source)
        #expect(doc.blocks.count > 20)
        #expect(text(doc) == source)
        #expect(matchingBlocks(in: doc, query: "line 1000").count == 1)
    }

    @Test func blocksStayBounded() {
        for source in [
            String(repeating: "x", count: 100_000), String(repeating: "\n", count: 100_000) + "x",
            "e" + String(repeating: "\u{301}", count: 100_000), String(repeating: "ab\n", count: 100_000),
        ] {
            let doc = MarkdownDocument.parsePlain(source)
            #expect(doc.blocks.allSatisfy { $0.plainText.unicodeScalars.count <= 1620 })
            #expect(doc.blocks.allSatisfy { $0.plainText.utf8.filter { $0 == 10 }.count < 20 })
        }
    }

    @Test func encodingsAndLineEnds() throws {
        let expected: [Node] = [.plain("Größe\nzwei")]
        let source = "Größe\r\nzwei\r\n"
        #expect(try MarkdownDocument.loadPlain(Data(source.utf8)).blocks == expected)
        #expect(try MarkdownDocument.loadPlain(Data([0xEF, 0xBB, 0xBF] + source.utf8)).blocks == expected)
        #expect(try MarkdownDocument.loadPlain(#require(source.data(using: .windowsCP1252))).blocks == expected)
        #expect(try MarkdownDocument.loadPlain(#require(source.data(using: .utf16))).blocks == expected)
    }

    @Test func emptyAndTooLarge() throws {
        #expect(try MarkdownDocument.loadPlain(Data()).blocks.isEmpty)
        let bytes = MarkdownDocument.maxBytes + 1
        #expect(throws: MarkdownDocument.LoadError.tooLarge(bytes: bytes)) { try MarkdownDocument.loadPlain(Data(count: bytes)) }
    }

    @Test func markdownByExtension() {
        #expect(MarkdownDocument.isMarkdown(pathExtension: "MD"))
        #expect(!MarkdownDocument.isMarkdown(pathExtension: "txt"))
        #expect(!MarkdownDocument.isMarkdown(pathExtension: ""))
    }
}
