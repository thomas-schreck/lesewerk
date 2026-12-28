import Foundation

/// Inline syntax added after parsing: bare URLs and e-mail addresses become
/// links (GitHub's autolink extension), "[^label]" becomes a footnote
/// reference. Runs on our depth-limited model, so recursion is safe.
final class InlineEnricher {
    private let footnoteLabels: [String: String]
    /// Lowercased labels in order of first reference; the index + 1 is the number.
    private(set) var referenced: [String] = []
    /// The numbers of the labels in `referenced`; searching that list for
    /// every reference took quadratic time.
    private var numbers: [String: Int] = [:]
    /// Formulas so far in the current top-level block.
    private var formulas = 0

    init(footnoteLabels: [String]) {
        var map: [String: String] = [:]
        for label in footnoteLabels { map[label.lowercased()] = label }
        self.footnoteLabels = map
    }

    func label(_ lowercased: String) -> String? { footnoteLabels[lowercased] }

    func startTopLevelBlock() { formulas = 0 }

    func enrichTopLevel(_ nodes: [Node]) -> [Node] {
        nodes.map { node -> Node in
            startTopLevelBlock()
            return enrich(node)
        }
    }

    /// Counts a formula; false past the limit, then it is shown as source.
    private func mayTypeset() -> Bool {
        formulas += 1
        return formulas <= MarkdownDocument.maxBlockFormulas
    }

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
            case .math(let tex, let display) where !mayTypeset(): out.append(.code(display ? "$$\(tex)$$" : "$\(tex)$"))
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
        case .math(let tex): mayTypeset() ? node : .code(language: "math", text: tex)
        case .code, .html, .rule, .diagram, .plain: node
        }
    }

    /// Footnote references and URLs. E-mail addresses are found by
    /// `EmailScanner`: as part of this pattern they took quadratic time on a
    /// long run without white space (80,000 characters: 68 s).
    private static let pattern = try! NSRegularExpression(pattern: #"\[\^([^\]\s]{1,64})\]|(?:https?://|www\.)[^\s<]+"#)

    private func split(_ text: String, inLink: Bool) -> Inline {
        let ns = text as NSString
        let length = ns.length
        var out: Inline = []
        var last = 0
        func plain(_ upTo: Int) {
            if upTo > last { out.append(.text(ns.substring(with: NSRange(location: last, length: upTo - last)))) }
        }
        // The next match of each kind at or after `cursor`. A match found
        // earlier is reused while it still lies ahead, so no part of the
        // text is searched again and again.
        var emails = EmailScanner(ns)
        var cursor = 0
        var nextPattern: NSTextCheckingResult?
        var nextEmail: NSRange?
        var patternDone = false
        while cursor < length {
            if !patternDone, nextPattern.map({ $0.range.location < cursor }) ?? true {
                nextPattern = Self.pattern.firstMatch(in: text, range: NSRange(location: cursor, length: length - cursor))
                patternDone = nextPattern == nil
            }
            if nextEmail.map({ $0.location < cursor }) ?? true { nextEmail = emails.next(from: cursor) }
            let m: NSRange
            let footnote: NSRange?
            if let p = nextPattern, p.range.location <= (nextEmail?.location ?? .max) {
                m = p.range
                footnote = p.range(at: 1).location != NSNotFound ? p.range(at: 1) : nil
            } else if let e = nextEmail {
                m = e
                footnote = nil
            } else {
                break
            }
            cursor = m.location + m.length
            if let footnote {
                let key = ns.substring(with: footnote).lowercased()
                guard let label = footnoteLabels[key] else { continue }
                plain(m.location)
                let number = numbers[key] ?? (referenced.count + 1)
                if numbers.updateValue(number, forKey: key) == nil { referenced.append(key) }
                out.append(.footnote(number: number, label: label))
                last = cursor
                continue
            }
            guard !inLink else { continue }
            let url = trimmedURL(ns.substring(with: m))
            guard !url.isEmpty else { continue }
            plain(m.location)
            let destination: String
            if url.contains("@"), !url.contains("/") {
                destination = "mailto:" + url
            } else if url.hasPrefix("www.") {
                destination = "http://" + url
            } else {
                destination = url
            }
            out.append(.link([.text(url)], destination: destination))
            last = m.location + (url as NSString).length
        }
        plain(length)
        return out.isEmpty ? [.text(text)] : out
    }

    /// GitHub's rules: trailing punctuation is not part of the URL, and a
    /// closing parenthesis only if it has an opening partner.
    private func trimmedURL(_ token: String) -> String {
        // On the UTF-8 bytes: the characters trimmed are ASCII, and
        // Substring.last/dropLast took quadratic time on a long run of ")"
        // (32,000 took 1.9 s). The parentheses are counted once.
        let bytes = Array(token.utf8)
        let punctuation = Array(".,:;!?\"'*_~".utf8)
        var end = bytes.count
        var unmatched = bytes.count(where: { $0 == UInt8(ascii: ")") }) - bytes.count(where: { $0 == UInt8(ascii: "(") })
        while end > 0 {
            let c = bytes[end - 1]
            if punctuation.contains(c) {
                end -= 1
            } else if c == UInt8(ascii: ")"), unmatched > 0 {
                end -= 1
                unmatched -= 1
            } else {
                break
            }
        }
        let s = String(decoding: bytes[..<end], as: UTF8.self)
        if s.hasPrefix("http"), !s.contains("://") || s.hasSuffix("://") { return "" }
        if s.hasPrefix("www."), s.count <= 4 { return "" }
        return String(s)
    }
}

/// Finds e-mail addresses like the pattern
/// `[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}`, in
/// linear time: each character is looked at a bounded number of times,
/// since a local part and a domain end at the next "@".
struct EmailScanner {
    private let chars: [UInt16]
    private var at = 0

    init(_ text: NSString) {
        var chars = [UInt16](repeating: 0, count: text.length)
        text.getCharacters(&chars, range: NSRange(location: 0, length: text.length))
        self.chars = chars
    }

    /// The first address that starts at or after `from`.
    mutating func next(from: Int) -> NSRange? {
        if at < from { at = from }
        while let a = firstAt(from: at) {
            at = a + 1
            var start = a
            while start > from, Self.isLocal(chars[start - 1]) { start -= 1 }
            guard start < a, let end = domainEnd(after: a) else { continue }
            return NSRange(location: start, length: end - start)
        }
        at = chars.count
        return nil
    }

    private func firstAt(from: Int) -> Int? {
        var i = from
        while i < chars.count {
            if chars[i] == 0x40 { return i }
            i += 1
        }
        return nil
    }

    /// The end of the longest valid domain after the "@" at `a`: labels
    /// separated by single dots, and a last part of two or more letters that
    /// begins a label after a dot.
    private func domainEnd(after a: Int) -> Int? {
        var i = a + 1
        var end: Int?
        var first = true
        while i < chars.count, Self.isLabel(chars[i]) {
            let labelStart = i
            while i < chars.count, Self.isLabel(chars[i]) { i += 1 }
            if !first {
                var letters = labelStart
                while letters < i, Self.isLetter(chars[letters]) { letters += 1 }
                if letters - labelStart >= 2 { end = letters }
            }
            first = false
            guard i + 1 < chars.count, chars[i] == 0x2E, Self.isLabel(chars[i + 1]) else { break }
            i += 1
        }
        return end
    }

    private static func isLetter(_ c: UInt16) -> Bool { (0x41 ... 0x5A).contains(c) || (0x61 ... 0x7A).contains(c) }
    private static func isDigit(_ c: UInt16) -> Bool { (0x30 ... 0x39).contains(c) }
    private static func isLabel(_ c: UInt16) -> Bool { isLetter(c) || isDigit(c) || c == 0x2D }
    private static func isLocal(_ c: UInt16) -> Bool {
        isLetter(c) || isDigit(c) || c == 0x2E || c == 0x5F || c == 0x25 || c == 0x2B || c == 0x2D
    }
}
