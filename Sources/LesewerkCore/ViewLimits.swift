/// Only top-level blocks are drawn lazily, so a list of a million items would
/// be a million views at once and hang the window. A block with more than
/// `MarkdownDocument.maxBlockElements` parts becomes a note and its text, in
/// small blocks like a text file.
func limitedToViews(_ node: Node) -> [Node] {
    guard node.elementCount > MarkdownDocument.maxBlockElements else { return [node] }
    let note = L("This part is too large to show formatted. Its text follows.")
    // The note comes first also because a document that starts with a plain
    // block counts as a text file (isPlain).
    return [.alert(.note, [.paragraph([.text(note)])])] + MarkdownDocument.parsePlain(node.plainText).blocks
}

extension Node {
    /// About how many views the block takes: blocks, list items, table cells
    /// and images. Recursion is safe here, the model bounds the depth.
    var elementCount: Int {
        switch self {
        case .paragraph(let inline):
            // A paragraph of images draws each one as a view.
            return 1 + inline.count(where: { if case .image = $0 { true } else { false } })
        case .quote(let nodes), .alert(_, let nodes):
            return 1 + Self.elementCount(nodes)
        case .list(_, let items):
            return items.reduce(1) { $0 + 1 + Self.elementCount($1.blocks) }
        case .footnotes(let notes):
            return notes.reduce(1) { $0 + 1 + Self.elementCount($1.blocks) }
        case .definitions(let definitions):
            return definitions.reduce(1) { $0 + 1 + Self.elementCount($1.descriptions) }
        case .table(let table):
            return 1 + table.header.count * (table.rows.count + 1)
        case .heading, .code, .html, .rule, .math, .diagram, .plain:
            return 1
        }
    }

    private static func elementCount(_ nodes: [Node]) -> Int {
        nodes.reduce(0) { $0 + $1.elementCount }
    }
}
