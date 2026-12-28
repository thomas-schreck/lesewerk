import Foundation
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

    /// The library never finishes the y axis of the first ones.
    @Test(arguments: [
        "y-axis 1 --> 1.0000000000000002", "y-axis \"t\" 100000000000000000 --> 100000000000000016",
        "line [1, 1.0000000000000002]", "bar [1e300, 2]", "bar [inf, 1]", "line [nan]",
    ])
    func chartWithUnsafeNumbersStaysCode(line: String) {
        #expect(!DiagramPolicy.isDrawable("xychart-beta\n  \(line)"))
        let doc = MarkdownDocument.parse("```mermaid\nxychart-beta\n  \(line)\n```\n")
        #expect(doc.blocks == [.code(language: "mermaid", text: "xychart-beta\n  \(line)")])
    }

    @Test func ordinaryChartsAreDrawn() {
        let chart = """
            xychart-beta
              title "Sales 2026"
              x-axis [jan, feb, mar]
              y-axis "EUR" -10.5 --> 11000
              bar [5000, 6000.25, 5000]
              line [0.001, 0.002, 3]
            """
        #expect(DiagramPolicy.isDrawable(chart))
    }

    @Test func manyEdgesInFewLinesStayCode() {
        let group = (0 ..< 40).map { "n\($0)" }.joined(separator: " & ")
        #expect(!DiagramPolicy.isDrawable("graph TD\n\(group) --> \(group)"))
        #expect(!DiagramPolicy.isDrawable("graph TD\n" + String(repeating: "a --> ", count: 1000) + "a"))
        #expect(DiagramPolicy.isDrawable("graph TD\na & b --> c & d\nd -- R & D --> e"))
        // "-" is a node name, and U+2028 does not end a line in the library.
        #expect(!DiagramPolicy.isDrawable("graph TD\na" + String(repeating: "===-", count: 1000)))
        let split = group.replacingOccurrences(of: "& ", with: "&\u{2028}")
        #expect(!DiagramPolicy.isDrawable("graph TD\n\(split) -->\u{2028}\(split)"))
        #expect(DiagramPolicy.isDrawable("graph TD\n%% " + String(repeating: "-", count: 5000) + "\na --> b"))
        let labelled = String(repeating: "a -- text --> b\n", count: MarkdownDocument.maxDiagramLines - 1)
        #expect(DiagramPolicy.isDrawable("graph TD\n" + labelled))
    }

    @Test func searchFindsDiagramSource() {
        let doc = MarkdownDocument.parse("intro\n\n```mermaid\ngraph TD\n  Parser --> View\n```\n")
        #expect(matchingBlocks(in: doc, query: "parser") == [1])
    }
}
