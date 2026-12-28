/// Syntax the parser does not know, handled on the source lines before
/// parsing: YAML front matter is dropped and footnote definitions are cut out
/// (their bodies are parsed separately). Fenced code is left alone.
struct Preprocessed {
    var source: String
    /// Footnote label to its Markdown source, in order of definition.
    var footnotes: [(label: String, source: String)]
}

func preprocess(_ source: String) -> Preprocessed {
    // "\r\n" is a single Character, so splitting at "\n" does not find it.
    var lines = source.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
    lines = droppingFrontMatter(lines)

    var kept: [Substring] = []
    var footnotes: [(label: String, source: String)] = []
    var seen = Set<String>()
    var fence: (char: Character, count: Int)?
    var i = 0
    while i < lines.count {
        let line = lines[i]
        let trimmed = line.drop { $0 == " " }
        let indent = line.count - trimmed.count
        if indent <= 3, let run = fenceRun(trimmed) {
            if let open = fence {
                if run.char == open.char, run.count >= open.count, trimmed.dropFirst(run.count).allSatisfy(\.isWhitespace) {
                    fence = nil
                }
            } else {
                fence = run
            }
            kept.append(line)
            i += 1
            continue
        }
        if fence == nil, indent <= 3, let (label, first) = footnoteStart(trimmed) {
            var body = [first]
            i += 1
            // Continuation: indented lines, and blank lines followed by one.
            while i < lines.count {
                if isIndented(lines[i]) {
                    body.append(unindented(lines[i]))
                    i += 1
                } else if lines[i].allSatisfy(\.isWhitespace), i + 1 < lines.count, isIndented(lines[i + 1]) {
                    body.append("")
                    i += 1
                } else {
                    break
                }
            }
            if seen.insert(label.lowercased()).inserted {
                footnotes.append((label, body.joined(separator: "\n")))
            }
            continue
        }
        kept.append(line)
        i += 1
    }
    return Preprocessed(source: kept.joined(separator: "\n"), footnotes: footnotes)
}

/// Front matter: "---" on the first line, "key: value" lines, closed by
/// "---" or "...". Anything else that starts with "---" is a thematic break.
private func droppingFrontMatter(_ lines: [Substring]) -> [Substring] {
    guard lines.first?.trimmingTrailingSpaces == "---", lines.count > 2 else { return lines }
    let firstContent = lines.dropFirst().first { !$0.allSatisfy(\.isWhitespace) } ?? ""
    guard firstContent.first?.isLetter == true || firstContent.first?.isNumber == true,
        firstContent.split(separator: ":", maxSplits: 1).count == 2 || firstContent.hasSuffix(":")
    else { return lines }
    for end in 1 ..< min(lines.count, 1000) where ["---", "..."].contains(lines[end].trimmingTrailingSpaces) {
        return Array(lines[(end + 1)...])
    }
    return lines
}

private func fenceRun(_ s: Substring) -> (char: Character, count: Int)? {
    guard let c = s.first, c == "`" || c == "~" else { return nil }
    let count = s.prefix { $0 == c }.count
    return count >= 3 ? (c, count) : nil
}

/// "[^label]: text" → (label, text).
private func footnoteStart(_ s: Substring) -> (String, Substring)? {
    guard s.hasPrefix("[^"), let close = s.firstIndex(of: "]") else { return nil }
    let label = s[s.index(s.startIndex, offsetBy: 2) ..< close]
    let rest = s[s.index(after: close)...]
    guard !label.isEmpty, label.count <= 64, !label.contains(where: \.isWhitespace), rest.hasPrefix(":") else { return nil }
    return (String(label), rest.dropFirst().drop { $0 == " " || $0 == "\t" })
}

private func isIndented(_ line: Substring) -> Bool {
    line.hasPrefix("    ") || line.hasPrefix("\t")
}

private func unindented(_ line: Substring) -> Substring {
    line.hasPrefix("\t") ? line.dropFirst() : line.dropFirst(4)
}

extension Substring {
    fileprivate var trimmingTrailingSpaces: Substring {
        var s = self
        while s.last == " " || s.last == "\t" { s = s.dropLast() }
        return s
    }
}
