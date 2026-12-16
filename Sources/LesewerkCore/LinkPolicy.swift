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
}
