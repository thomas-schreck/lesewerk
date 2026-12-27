import Foundation

/// Text files that are not Markdown: shown line by line as written, with no
/// markup interpreted.
extension MarkdownDocument {
    /// One Text view per block. The search jumps to the top of a block, so a
    /// block must fit into a window of the default size (about 24 lines);
    /// text is selected per block, so it should not be tiny either.
    static let plainLines = 5 ... 20
    static let plainBlockLength = 1600

    /// Everything the app opens that is not known to be Markdown is text.
    public static func isMarkdown(pathExtension: String) -> Bool {
        LinkPolicy.markdownExtensions.contains(pathExtension.lowercased())
    }

    public var isPlain: Bool {
        if case .plain? = blocks.first { return true }
        return false
    }

    public static func loadPlain(_ data: Data) throws(LoadError) -> MarkdownDocument {
        guard data.count <= maxBytes else { throw .tooLarge(bytes: data.count) }
        return parsePlain(decodePlain(data))
    }

    /// Old text files are often not UTF-8: UTF-16 is recognized by its byte
    /// order mark, other invalid UTF-8 is read as Windows Latin 1.
    private static func decodePlain(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
            let text = String(data: data, encoding: .utf16)
        {
            return text
        }
        let bytes = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        return String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .windowsCP1252)
            ?? String(decoding: bytes, as: UTF8.self)
    }

    /// Blocks end at a blank line where possible, which then starts the next
    /// block. Longer lines than a block may hold are broken.
    public static func parsePlain(_ source: String) -> MarkdownDocument {
        var blocks: [Node] = []
        var lines: [Substring] = []
        var length = 0
        func flush() {
            guard !lines.isEmpty else { return }
            blocks.append(.plain(lines.joined(separator: "\n")))
            lines = []
            length = 0
        }
        func add(_ line: Substring, count: Int) {
            if lines.count >= plainLines.upperBound || length + count > plainBlockLength
                || (line.isEmpty && lines.count >= plainLines.lowerBound)
            {
                flush()
            }
            lines.append(line)
            length += count
        }
        var all = source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        while all.last?.isEmpty == true { all.removeLast() }
        for line in all {
            // Scalars, not characters: a single character can be arbitrarily long.
            var rest = line.unicodeScalars[...]
            while let end = rest.index(rest.startIndex, offsetBy: plainBlockLength, limitedBy: rest.endIndex), end < rest.endIndex {
                add(Substring(rest[..<end]), count: plainBlockLength)
                rest = rest[end...]
            }
            add(Substring(rest), count: rest.count)
        }
        flush()
        return MarkdownDocument(blocks: blocks)
    }
}
