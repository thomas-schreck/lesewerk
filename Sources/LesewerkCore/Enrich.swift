import Foundation

/// Inline syntax added after parsing: bare URLs and e-mail addresses become
/// links (GitHub's autolink extension), "[^label]" becomes a footnote
/// reference. Runs on our depth-limited model, so recursion is safe.
final class InlineEnricher {
    private let footnoteLabels: [String: String]
    /// Lowercased labels in order of first reference; the index + 1 is the number.
    private(set) var referenced: [String] = []

    init(footnoteLabels: [String]) {
        var map: [String: String] = [:]
        for label in footnoteLabels { map[label.lowercased()] = label }
        self.footnoteLabels = map
    }

    func label(_ lowercased: String) -> String? { footnoteLabels[lowercased] }

    func enrich(_ inline: Inline, inLink: Bool = false) -> Inline {
        var out: Inline = []
        for span in inline {
            switch span {
            case .text(let s): out += split(s, inLink: inLink)
            case .emphasis(let i): out.append(.emphasis(enrich(i, inLink: inLink)))
            case .strong(let i): out.append(.strong(enrich(i, inLink: inLink)))
            case .strikethrough(let i): out.append(.strikethrough(enrich(i, inLink: inLink)))
            case .underline(let i): out.append(.underline(enrich(i, inLink: inLink)))
            case .link(let i, let destination): out.append(.link(enrich(i, inLink: true), destination: destination))
            default: out.append(span)
            }
        }
        return out
    }

    func enrich(_ nodes: [Node]) -> [Node] {
        nodes.map(enrich)
    }

    func enrich(_ node: Node) -> Node {
        switch node {
        case .heading(let level, let i): .heading(level: level, enrich(i))
        case .paragraph(let i): .paragraph(enrich(i))
        case .quote(let n): .quote(enrich(n))
        case .alert(let kind, let n): .alert(kind, enrich(n))
        case .list(let tight, let items):
            .list(tight: tight, items: items.map { ListItem(marker: $0.marker, checked: $0.checked, blocks: enrich($0.blocks)) })
        case .table(let t):
            .table(Table(header: t.header.map { enrich($0) }, alignments: t.alignments, rows: t.rows.map { $0.map { enrich($0) } }))
        case .definitions(let defs):
            .definitions(defs.map { Definition(term: enrich($0.term), descriptions: enrich($0.descriptions)) })
        case .footnotes(let notes):
            .footnotes(notes.map { Footnote(number: $0.number, label: $0.label, blocks: enrich($0.blocks)) })
        case .code, .html, .rule, .math, .diagram: node
        }
    }

    private static let pattern = try! NSRegularExpression(
        pattern: #"\[\^([^\]\s]{1,64})\]|(?:https?://|www\.)[^\s<]+|[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#)

    private func split(_ text: String, inLink: Bool) -> Inline {
        let ns = text as NSString
        var out: Inline = []
        var last = 0
        func plain(_ upTo: Int) {
            if upTo > last { out.append(.text(ns.substring(with: NSRange(location: last, length: upTo - last)))) }
        }
        for m in Self.pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: m.range)
            if m.range(at: 1).location != NSNotFound {
                let key = ns.substring(with: m.range(at: 1)).lowercased()
                guard let label = footnoteLabels[key] else { continue }
                plain(m.range.location)
                if !referenced.contains(key) { referenced.append(key) }
                out.append(.footnote(number: referenced.firstIndex(of: key)! + 1, label: label))
                last = m.range.location + m.range.length
                continue
            }
            guard !inLink else { continue }
            let url = trimmedURL(token)
            guard !url.isEmpty else { continue }
            plain(m.range.location)
            let destination: String
            if url.contains("@"), !url.contains("/") {
                destination = "mailto:" + url
            } else if url.hasPrefix("www.") {
                destination = "http://" + url
            } else {
                destination = url
            }
            out.append(.link([.text(url)], destination: destination))
            last = m.range.location + (url as NSString).length
        }
        plain(ns.length)
        return out.isEmpty ? [.text(text)] : out
    }

    /// GitHub's rules: trailing punctuation is not part of the URL, and a
    /// closing parenthesis only if it has an opening partner.
    private func trimmedURL(_ token: String) -> String {
        var s = Substring(token)
        while let c = s.last {
            if ".,:;!?\"'*_~".contains(c) {
                s = s.dropLast()
            } else if c == ")", s.filter({ $0 == ")" }).count > s.filter({ $0 == "(" }).count {
                s = s.dropLast()
            } else {
                break
            }
        }
        if s.hasPrefix("http"), !s.contains("://") || s.hasSuffix("://") { return "" }
        if s.hasPrefix("www."), s.count <= 4 { return "" }
        return String(s)
    }
}
