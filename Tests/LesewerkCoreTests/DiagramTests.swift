import LesewerkCore
import Testing

/// Mermaid blocks (#8): drawn within the size limits, else shown as code.
@Suite struct DiagramTests {
    @Test func mermaidBlockBecomesDiagram() {
        let doc = MarkdownDocument.parse("```mermaid\ngraph TD\n  A --> B\n```\n\n```Mermaid title\nflowchart LR\n```\n")
        #expect(doc.blocks == [.diagram("graph TD\n  A --> B"), .diagram("flowchart LR")])
    }

    @Test func otherLanguagesStayCode() {
        let doc = MarkdownDocument.parse("```merma\nx\n```\n\n    graph TD\n")
        #expect(doc.blocks == [.code(language: "merma", text: "x"), .code(language: nil, text: "graph TD")])
    }

    @Test func limits() {
        let tooManyLines = "graph TD\n" + String(repeating: "a --> b\n", count: MarkdownDocument.maxDiagramLines)
        let tooLong = "graph TD\na[\"" + String(repeating: "x", count: MarkdownDocument.maxDiagramLength) + "\"]"
        for source in [tooManyLines, tooLong] {
            let doc = MarkdownDocument.parse("```mermaid\n\(source)\n```\n")
            guard case .code(let language, _) = doc.blocks.first else {
                Issue.record("expected code, got \(doc.blocks)")
                continue
            }
            #expect(language == "mermaid")
        }
    }

    @Test func searchFindsDiagramSource() {
        let doc = MarkdownDocument.parse("intro\n\n```mermaid\ngraph TD\n  Parser --> View\n```\n")
        #expect(matchingBlocks(in: doc, query: "parser") == [1])
    }
}
