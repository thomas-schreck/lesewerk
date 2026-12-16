import Foundation

/// What a click on a link in a document may do. A document is untrusted:
/// links must not start programs, open arbitrary local files or reach
/// unknown URL schemes (`file:` to an app, `x-apple.systempreferences:`,
/// `javascript:`, custom app schemes).
public enum LinkTarget: Equatable, Sendable {
    /// http, https and mailto, opened by the system.
    case external(URL)
    /// Another Markdown file, opened in lesewerk.
    case markdown(URL)
    /// A heading in this document ("#installation").
    case anchor(String)
    case blocked
}

public enum LinkPolicy {
    public static let externalSchemes: Set<String> = ["http", "https", "mailto"]
    public static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn"]

    /// `base` is the URL of the document the link is in.
    public static func target(of destination: String, base: URL?) -> LinkTarget {
        let trimmed = destination.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") {
            let anchor = String(trimmed.dropFirst())
            return anchor.isEmpty ? .blocked : .anchor(anchor.removingPercentEncoding ?? anchor)
        }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme.count > 1 {
            if externalSchemes.contains(scheme), url.host != nil || scheme == "mailto" { return .external(url) }
            if scheme == "file" { return markdownTarget(url) }
            return .blocked
        }
        // Relative path, possibly with a fragment ("other.md#usage").
        guard let base, base.isFileURL, !trimmed.isEmpty else { return .blocked }
        let path = String(trimmed.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
        let decoded = path.removingPercentEncoding ?? path
        guard !decoded.isEmpty else { return .blocked }
        return markdownTarget(URL(fileURLWithPath: decoded, relativeTo: base.deletingLastPathComponent()).standardizedFileURL)
    }

    private static func markdownTarget(_ url: URL) -> LinkTarget {
        markdownExtensions.contains(url.pathExtension.lowercased()) ? .markdown(url) : .blocked
    }

    /// True if a link's text is a web address of another host than the one
    /// it leads to, as in `[https://bank.example](https://evil.example)`:
    /// lesewerk asks before opening it. Text that is not an address (a
    /// sentence, a name) is fine.
    public static func isDeceptive(text: String, destination: String) -> Bool {
        guard let shown = shownHost(text.trimmingCharacters(in: .whitespacesAndNewlines)),
            let url = URL(string: destination.trimmingCharacters(in: .whitespaces)),
            let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host
        else { return false }
        return normalized(shown) != normalized(host)
    }

    /// The host of text that reads as a web address: "https://a.example/x",
    /// "www.a.example" or "a.example/x"; nil for anything else.
    private static func shownHost(_ text: String) -> String? {
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            return url.host
        }
        let host = String(text.prefix { $0 != "/" && $0 != "?" && $0 != "#" })
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }),
            labels.last!.allSatisfy(\.isLetter), labels.last!.count >= 2
        else { return nil }
        return host
    }

    private static func normalized(_ host: String) -> String {
        var h = host.lowercased()
        if h.hasSuffix(".") { h.removeLast() }
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }
}
