import Foundation

/// Search works on top-level blocks: `n`/`N` jump from block to block, the
/// views highlight every occurrence inside them.
public func matchingBlocks(in document: MarkdownDocument, query: String) -> [Int] {
    guard !query.isEmpty else { return [] }
    return document.blocks.indices.filter {
        document.blocks[$0].plainText.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

/// GitHub's heading anchors: lowercase, spaces to hyphens, punctuation
/// dropped. Duplicate headings get "-1", "-2", ... like on GitHub.
public func headingAnchors(in document: MarkdownDocument) -> [String: Int] {
    var anchors: [String: Int] = [:]
    var seen: [String: Int] = [:]
    for (index, node) in document.blocks.enumerated() {
        if case .footnotes(let notes) = node {
            for note in notes { anchors["fn-" + note.label.lowercased()] = index }
        }
        guard case .heading(_, let inline) = node else { continue }
        let base = slug(inline.plainText)
        let n = seen[base, default: 0]
        seen[base] = n + 1
        let anchor = n == 0 ? base : "\(base)-\(n)"
        if anchors[anchor] == nil { anchors[anchor] = index }
    }
    return anchors
}

public func slug(_ text: String) -> String {
    String(
        text.lowercased().unicodeScalars.compactMap { scalar -> Character? in
            if scalar == " " { return "-" }
            if scalar == "-" || scalar == "_" || CharacterSet.alphanumerics.contains(scalar) { return Character(scalar) }
            return nil
        })
}
