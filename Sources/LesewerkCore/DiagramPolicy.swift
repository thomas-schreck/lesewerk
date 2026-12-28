import Foundation

/// Mermaid sources the diagram library cannot lay out in reasonable time,
/// although they are short. They are shown as source.
public enum DiagramPolicy {
    /// One line can hold many edges: "a & b --> c & d" has four.
    public static let maxEdges = 600

    public static func isDrawable(_ source: String) -> Bool {
        let lines = source.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        if lines.contains(where: { $0.lowercased().hasPrefix("xychart") }), !hasSafeNumbers(source) { return false }
        var edges = 0
        // Lines as the library splits them: other line separators (U+2028)
        // are white space to it, between the nodes of one group.
        for line in source.utf8.split(separator: UInt8(ascii: "\n")) {
            edges += edgeBound(line)
            if edges > maxEdges { return false }
        }
        return true
    }

    /// The library steps along the y axis by about a sixth of its range. If
    /// that step is lost in rounding (1 --> 1.0000000000000002), it never
    /// reaches the end and fills the memory. So all numbers must be finite,
    /// not huge, and either equal or clearly apart.
    private static func hasSafeNumbers(_ source: String) -> Bool {
        let separators = CharacterSet(charactersIn: ",;[]\"").union(.whitespacesAndNewlines)
        let numbers = source.replacingOccurrences(of: "-->", with: " ")
            .components(separatedBy: separators).compactMap { Double($0) }.sorted()
        guard numbers.allSatisfy({ $0.isFinite && abs($0) <= 1e12 }) else { return false }
        let largest = numbers.map { abs($0) }.max() ?? 0
        return zip(numbers, numbers.dropFirst()).allSatisfy { $0 == $1 || $1 - $0 > largest * 1e-9 }
    }

    /// At least the number of edges in a line: each run of two or more of
    /// "-", "=" and "." may be an arrow; with "&", every node of one group is
    /// connected to every node of the next. "-" is also a node name, so
    /// "===-===-===" has an arrow at every "=" after a "-".
    private static func edgeBound(_ line: Substring.UTF8View) -> Int {
        var arrows = 0
        var previous: UInt8 = 0
        var run = 0
        var ampersands = 0
        for c in line {
            if c == UInt8(ascii: "-") || c == UInt8(ascii: "=") || c == UInt8(ascii: ".") {
                run += 1
                let afterNode = c == UInt8(ascii: "=") && previous == UInt8(ascii: "-")
                if run == 2 || (run > 2 && afterNode) { arrows += 1 }
            } else {
                run = 0
                if c == UInt8(ascii: "&") { ampersands += 1 }
            }
            previous = c
        }
        guard ampersands > 0, arrows > 0 else { return arrows }
        let nodes = ampersands + arrows + 1
        return nodes * nodes / 4
    }
}
