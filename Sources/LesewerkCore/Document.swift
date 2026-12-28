import Foundation
import MarkdownKit

/// A parsed Markdown file in a small model of our own, built so the views
/// can walk it recursively without risk: MarkdownKit parses arbitrarily deep
/// nesting without trouble (50,000 nested quotes take milliseconds), but a
/// tree that deep would overflow the stack of any recursive renderer. Every
/// block deeper than `maxBlockDepth` and every inline span deeper than
/// `maxInlineDepth` is flattened into plain text, collected iteratively.
public struct MarkdownDocument: Sendable, Equatable {
    public let blocks: [Node]

    /// Larger files are refused before parsing; parsing time grows faster
    /// than linearly for some inputs (deeply nested lists).
    public static let maxBytes = 8 << 20
    public static let maxBlockDepth = 24
    public static let maxInlineDepth = 24
    /// Longer formulas are shown as TeX source instead of typeset: the
    /// typesetter's time grows with the formula, and real formulas are short.
    public static let maxFormulaLength = 1000
    /// Larger Mermaid diagrams are shown as source: the layout time grows
    /// steeply with the number of edges (300 dense edges take about 1 s,
    /// 1600 more than 2 minutes).
    public static let maxDiagramLines = 300
    public static let maxDiagramLength = 20_000
    /// The window draws top-level blocks as they scroll into view, but each
    /// one as a whole. These two limits hold for each of them (the footnotes
    /// count as one): formulas past the first are shown as source, blocks
    /// past the second as plain text (see ViewLimits.swift).
    public static let maxBlockFormulas = 1000
    public static let maxBlockElements = 20_000

    public enum LoadError: Error, Equatable {
        case tooLarge(bytes: Int)
    }

    public init(blocks: [Node]) {
        self.blocks = blocks
    }

    /// Decodes as UTF-8 (invalid bytes become U+FFFD) and parses.
    public static func load(_ data: Data) throws(LoadError) -> MarkdownDocument {
        guard data.count <= maxBytes else { throw .tooLarge(bytes: data.count) }
        return parse(String(decoding: data, as: UTF8.self))
    }

    public static func parse(_ source: String) -> MarkdownDocument {
        let pre = preprocess(source)
        let enricher = InlineEnricher(footnoteLabels: pre.footnotes.map(\.label))
        var blocks = enricher.enrichTopLevel(parseBlocks(pre.source, depth: 0))
        // Footnotes in order of first reference, like GitHub; a footnote
        // that references another one may add to the list while it grows.
        let bodies = Dictionary(pre.footnotes.map { ($0.label.lowercased(), $0.source) }, uniquingKeysWith: { a, _ in a })
        var notes: [Footnote] = []
        var index = 0
        enricher.startTopLevelBlock()
        while index < enricher.referenced.count {
            let key = enricher.referenced[index]
            let body = enricher.enrich(parseBlocks(bodies[key] ?? "", depth: 1))
            notes.append(Footnote(number: index + 1, label: enricher.label(key) ?? key, blocks: body))
            index += 1
        }
        if !notes.isEmpty { blocks.append(.footnotes(notes)) }
        return MarkdownDocument(blocks: blocks.flatMap(limitedToViews))
    }

    private static func parseBlocks(_ source: String, depth: Int) -> [Node] {
        guard case .document(let blocks) = MathMarkdownParser.standard.parse(source) else { return [] }
        return convert(blocks, depth: depth)
    }
}

public indirect enum Node: Sendable, Equatable {
    case heading(level: Int, Inline)
    case paragraph(Inline)
    case quote([Node])
    case list(tight: Bool, items: [ListItem])
    case code(language: String?, text: String)
    /// Raw HTML is shown as source, never interpreted.
    case html(String)
    case rule
    case table(Table)
    case definitions([Definition])
    /// GitHub's "> [!NOTE]" boxes.
    case alert(AlertKind, [Node])
    /// The footnotes, collected at the end of the document.
    case footnotes([Footnote])
    /// A display formula in TeX ("$$" lines or a "math" code block).
    case math(String)
    /// A Mermaid diagram (a "mermaid" code block within the size limits).
    case diagram(String)
    /// Lines of a file that is not Markdown, as written (see PlainFile.swift).
    case plain(String)
}

public enum AlertKind: String, Sendable, Equatable, CaseIterable {
    case note, tip, important, warning, caution
}

public struct Footnote: Sendable, Equatable {
    public let number: Int
    public let label: String
    public let blocks: [Node]
}

public struct ListItem: Sendable, Equatable {
    /// "•", "1." or "3)".
    public let marker: String
    /// nil for a plain item, else the state of a task list checkbox.
    public let checked: Bool?
    public let blocks: [Node]
}

public enum ColumnAlignment: Sendable, Equatable {
    case leading, center, trailing
}

public struct Table: Sendable, Equatable {
    public let header: [Inline]
    public let alignments: [ColumnAlignment]
    /// Every row has exactly `header.count` cells.
    public let rows: [[Inline]]
}

public struct Definition: Sendable, Equatable {
    public let term: Inline
    public let descriptions: [Node]
}

public typealias Inline = [Span]

public indirect enum Span: Sendable, Equatable {
    case text(String)
    case code(String)
    case emphasis(Inline)
    case strong(Inline)
    case strikethrough(Inline)
    case underline(Inline)
    /// `destination` is the link as written; `LinkPolicy` decides what a click does.
    case link(Inline, destination: String?)
    /// Images are never loaded (no network, no image decoders); the view
    /// shows the alt text and the source.
    case image(alt: String, source: String?)
    case lineBreak
    /// A footnote reference, shown as its number; links to "#fn-<label>".
    case footnote(number: Int, label: String)
    /// A formula in TeX: "$…$" (inline) or "$$…$$" within a line (display).
    case math(String, display: Bool)
}

// MARK: - Conversion

private func convert(_ blocks: Blocks, depth: Int) -> [Node] {
    blocks.compactMap { convert($0, depth: depth) }
}

private func convert(_ block: Block, depth: Int) -> Node? {
    if depth >= MarkdownDocument.maxBlockDepth {
        let text = flatText(block)
        return text.isEmpty ? nil : .paragraph([.text(text)])
    }
    switch block {
    case .blockquote(let blocks):
        if let (kind, rest) = alert(blocks) {
            return .alert(kind, convert(rest, depth: depth + 1))
        }
        return .quote(convert(blocks, depth: depth + 1))
    case .document(let blocks):
        return .quote(convert(blocks, depth: depth + 1))
    case .list(_, let tight, let items):
        let converted = items.compactMap { item -> ListItem? in
            guard case .listItem(let type, _, let blocks) = item else { return nil }
            var checked: Bool?
            var marker = type
            if case .task(let inner, let isChecked) = type {
                checked = isChecked
                marker = inner
            }
            let text: String
            switch marker {
            case .ordered(let n, let delimiter): text = "\(n)\(delimiter)"
            default: text = "•"
            }
            return ListItem(marker: text, checked: checked, blocks: convert(blocks, depth: depth + 1))
        }
        return .list(tight: tight, items: converted)
    case .listItem(_, _, let blocks):
        // Only reachable for a malformed tree; keep the content.
        return .quote(convert(blocks, depth: depth + 1))
    case .paragraph(let text):
        return .paragraph(convert(text, depth: 0))
    case .heading(let level, let text):
        return .heading(level: min(max(level, 1), 6), convert(text, depth: 0))
    case .indentedCode(let lines):
        return .code(language: nil, text: joined(lines))
    case .fencedCode(let info, let lines):
        let language = info?.split(separator: " ").first.map(String.init)
        let text = joined(lines)
        if language?.lowercased() == "mermaid", lines.count <= MarkdownDocument.maxDiagramLines,
            text.count <= MarkdownDocument.maxDiagramLength, DiagramPolicy.isDrawable(text)
        {
            return .diagram(text)
        }
        return .code(language: language, text: text)
    case .htmlBlock(let lines):
        return .html(joined(lines))
    case .custom(let custom):
        guard let math = custom as? MathBlock else { return nil }
        // Longer formulas are shown as their source; see maxFormulaLength.
        return math.tex.count <= MarkdownDocument.maxFormulaLength ? .math(math.tex) : .code(language: "math", text: math.tex)
    case .referenceDef:
        return nil
    case .thematicBreak:
        return .rule
    case .table(let header, let alignments, let rows):
        let columns = header.count
        let align = (0 ..< columns).map { c -> ColumnAlignment in
            guard c < alignments.count else { return .leading }
            switch alignments[c] {
            case .center: return .center
            case .right: return .trailing
            default: return .leading
            }
        }
        let body = rows.map { row in
            (0 ..< columns).map { c in c < row.count ? convert(row[c], depth: 0) : [] }
        }
        return .table(Table(header: header.map { convert($0, depth: 0) }, alignments: align, rows: body))
    case .definitionList(let definitions):
        return .definitions(
            definitions.map {
                Definition(term: convert($0.item, depth: 0), descriptions: convert($0.descriptions, depth: depth + 1))
            })
    }
}

/// A quote is a GitHub alert if its first line is exactly "[!NOTE]" (or
/// TIP, IMPORTANT, WARNING, CAUTION). Returns the kind and the quote's
/// blocks without that line.
private func alert(_ blocks: Blocks) -> (AlertKind, Blocks)? {
    guard case .paragraph(let text)? = blocks.first else { return nil }
    var marker = ""
    var rest = Text()
    var lineEnded = false
    for fragment in text {
        if lineEnded {
            rest.append(fragment: fragment)
            continue
        }
        switch fragment {
        case .text(let s): marker += s
        case .delimiter(let ch, let n, _): marker += String(repeating: ch, count: n)
        case .softLineBreak, .hardLineBreak: lineEnded = true
        default: return nil
        }
        if marker.count > 12 { return nil }
    }
    let trimmed = marker.trimmingCharacters(in: .whitespaces)
    guard trimmed.hasPrefix("[!"), trimmed.hasSuffix("]"),
        let kind = AlertKind(rawValue: trimmed.dropFirst(2).dropLast().lowercased())
    else { return nil }
    var remaining = Blocks(blocks.dropFirst())
    if !rest.isEmpty { remaining.insert(.paragraph(rest), at: 0) }
    return (kind, remaining)
}

/// Not private for the test of its running time.
func convert(_ text: Text, depth: Int) -> Inline {
    var spans: Inline = []
    // Adjacent text is merged so the views get fewer, longer runs. Collected
    // here and not in the last span, which would copy it for every line of a
    // paragraph (quadratic time).
    var run = ""
    func append(_ span: Span) {
        if !run.isEmpty { spans.append(.text(run)) }
        run = ""
        spans.append(span)
    }
    for fragment in text {
        if depth >= MarkdownDocument.maxInlineDepth {
            run += flatText(fragment)
            continue
        }
        switch fragment {
        case .text(let s): run += s
        case .code(let s): append(.code(String(s)))
        case .emph(let t): append(.emphasis(convert(t, depth: depth + 1)))
        case .strong(let t): append(.strong(convert(t, depth: depth + 1)))
        case .strikethrough(let t): append(.strikethrough(convert(t, depth: depth + 1)))
        case .underline(let t): append(.underline(convert(t, depth: depth + 1)))
        case .link(let t, let destination, _):
            append(.link(convert(t, depth: depth + 1), destination: destination))
        case .autolink(let type, let s):
            let destination = type == .email ? "mailto:\(s)" : String(s)
            append(.link([.text(String(s))], destination: destination))
        case .image(let t, let source, _):
            append(.image(alt: flatText(t), source: source))
        // MarkdownKit stores inline HTML without its angle brackets.
        case .html(let s): run += "<\(s)>"
        case .delimiter(let ch, let n, _): run += String(repeating: ch, count: n)
        case .softLineBreak: run += " "
        case .hardLineBreak: append(.lineBreak)
        case .custom(let c):
            if let math = c as? MathFragment {
                append(
                    math.tex.count <= MarkdownDocument.maxFormulaLength ? .math(math.tex, display: math.display) : .code(math.source))
            } else {
                run += c.rawDescription
            }
        }
    }
    if !run.isEmpty { spans.append(.text(run)) }
    return spans
}

private func joined(_ lines: Lines) -> String {
    var s = lines.joined()
    while s.hasSuffix("\n") { s.removeLast() }
    return s
}

// MARK: - Iterative plain text

private enum Pending {
    case block(Block)
    case fragment(TextFragment)
    case literal(String)
}

private func flatText(_ block: Block) -> String { flatText([.block(block)]) }
private func flatText(_ fragment: TextFragment) -> String { flatText([.fragment(fragment)]) }
private func flatText(_ text: Text) -> String { flatText(text.reversed().map { .fragment($0) }) }

/// Plain text of an arbitrarily deep subtree with an explicit stack, so depth
/// costs heap, not call stack. `stack` is popped from the end.
private func flatText(_ start: [Pending]) -> String {
    var stack = start
    var out = ""
    func push(_ blocks: Blocks, separator: String = "\n") {
        for b in blocks.reversed() {
            stack.append(.literal(separator))
            stack.append(.block(b))
        }
    }
    func push(_ text: Text) {
        for f in text.reversed() { stack.append(.fragment(f)) }
    }
    while let item = stack.popLast() {
        switch item {
        case .literal(let s):
            if !(s == "\n" && (out.isEmpty || out.hasSuffix("\n"))) { out += s }
        case .block(let block):
            switch block {
            case .document(let bs), .blockquote(let bs), .list(_, _, let bs), .listItem(_, _, let bs):
                push(bs)
            case .paragraph(let t), .heading(_, let t):
                push(t)
            case .indentedCode(let l), .fencedCode(_, let l), .htmlBlock(let l):
                out += joined(l)
            case .table(let header, _, let rows):
                for row in ([header] + Array(rows)).reversed() {
                    stack.append(.literal("\n"))
                    for cell in row.reversed() {
                        stack.append(.literal(" "))
                        push(cell)
                    }
                }
            case .definitionList(let defs):
                for d in defs.reversed() {
                    push(d.descriptions)
                    stack.append(.literal("\n"))
                    push(d.item)
                }
            case .referenceDef, .thematicBreak, .custom:
                break
            }
        case .fragment(let fragment):
            switch fragment {
            case .text(let s), .code(let s), .autolink(_, let s): out += s
            case .html(let s): out += "<\(s)>"
            case .emph(let t), .strong(let t), .strikethrough(let t), .underline(let t), .link(let t, _, _), .image(let t, _, _):
                push(t)
            case .delimiter(let ch, let n, _): out += String(repeating: ch, count: n)
            case .softLineBreak, .hardLineBreak: out += " "
            case .custom(let c): out += c.rawDescription
            }
        }
    }
    return out
}
