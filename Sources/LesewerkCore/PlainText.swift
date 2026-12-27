/// Plain text of the model, for search and anchors. Recursion is safe here:
/// `MarkdownDocument` bounds the depth.
extension Node {
    public var plainText: String {
        switch self {
        case .heading(_, let inline), .paragraph(let inline):
            return inline.plainText
        case .quote(let nodes), .alert(_, let nodes):
            return nodes.map(\.plainText).joined(separator: "\n")
        case .footnotes(let notes):
            return notes.map { ["\($0.number)."] + $0.blocks.map(\.plainText) }.map { $0.joined(separator: " ") }
                .joined(separator: "\n")
        case .list(_, let items):
            return items.map { $0.blocks.map(\.plainText).joined(separator: "\n") }.joined(separator: "\n")
        case .code(_, let text), .html(let text), .math(let text), .diagram(let text), .plain(let text):
            return text
        case .rule:
            return ""
        case .table(let table):
            return ([table.header] + table.rows).map { $0.map(\.plainText).joined(separator: " ") }.joined(separator: "\n")
        case .definitions(let defs):
            return defs.map { ([$0.term.plainText] + $0.descriptions.map(\.plainText)).joined(separator: "\n") }
                .joined(separator: "\n")
        }
    }
}

extension Array where Element == Span {
    public var plainText: String {
        map { span -> String in
            switch span {
            case .text(let s), .code(let s), .math(let s, _): return s
            case .emphasis(let i), .strong(let i), .strikethrough(let i), .underline(let i), .link(let i, _): return i.plainText
            case .image(let alt, _): return alt
            case .lineBreak: return " "
            case .footnote(let number, _): return "[\(number)]"
            }
        }.joined()
    }
}
