import LesewerkCore
import Testing

/// TeX formulas (#7): upstream MathMarkdownParser rules, our model and limits.
@Suite struct MathTests {
    @Test func inlineAndDisplayInLine() {
        let doc = MarkdownDocument.parse("Area $\\pi r^2$ and $$E = mc^2$$ here.\n")
        #expect(
            doc.blocks == [
                .paragraph([
                    .text("Area "), .math("\\pi r^2", display: false), .text(" and "), .math("E = mc^2", display: true), .text(" here."),
                ])
            ])
    }

    @Test func blockFormulas() {
        let doc = MarkdownDocument.parse("$$\nx = \\frac{-b}{2a}\n$$\n\n```math\na_1 * b_2\n```\n")
        #expect(doc.blocks == [.math("x = \\frac{-b}{2a}"), .math("a_1 * b_2")])
    }

    @Test func markdownInsideFormulaIsNotParsed() {
        let doc = MarkdownDocument.parse("$a_1 * b_2 * c_3$\n")
        #expect(doc.blocks == [.paragraph([.math("a_1 * b_2 * c_3", display: false)])])
    }

    @Test func pricesStayText() {
        let doc = MarkdownDocument.parse("It costs $5 and $6 today.\n")
        #expect(doc.blocks == [.paragraph([.text("It costs $5 and $6 today.")])])
    }

    @Test func codeStaysCode() {
        let doc = MarkdownDocument.parse("`$x$` and\n\n```\n$$\n```\n")
        #expect(doc.blocks == [.paragraph([.code("$x$"), .text(" and")]), .code(language: nil, text: "$$")])
    }

    @Test func overlongFormulasBecomeSource() {
        let tex = String(repeating: "x+", count: MarkdownDocument.maxFormulaLength)
        let doc = MarkdownDocument.parse("$\(tex)1$\n\n$$\n\(tex)1\n$$\n")
        #expect(doc.blocks == [.paragraph([.code("$\(tex)1$")]), .code(language: "math", text: "\(tex)1")])
    }

    @Test func searchFindsTeX() {
        let doc = MarkdownDocument.parse("intro\n\n$$\n\\sqrt{2}\n$$\n")
        #expect(matchingBlocks(in: doc, query: "sqrt") == [1])
    }
}
