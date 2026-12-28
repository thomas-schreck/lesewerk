import Foundation

/// Where an image in a document points. Only local files are ever loaded:
/// a remote image would tell its server that the document was opened.
public enum ImageSource: Equatable, Sendable {
    case local(URL)
    case remote(URL)
    /// data: URLs, other schemes, empty paths.
    case invalid
}

/// The image formats lesewerk decodes, recognized by their first bytes, not
/// by the file name: the system decoders support many more formats, and
/// each is attack surface.
public enum ImageFormat: String, Sendable, CaseIterable {
    case png, jpeg, gif

    /// The type identifier ImageIO must report for the data.
    public var typeIdentifier: String {
        switch self {
        case .png: "public.png"
        case .jpeg: "public.jpeg"
        case .gif: "com.compuserve.gif"
        }
    }
}

public enum ImagePolicy {
    /// Files larger than this are not read.
    public static let maxFileBytes = 20 << 20
    /// Images with more pixels are not decoded (a small PNG can claim a
    /// huge size and take gigabytes when decoded).
    public static let maxPixels = 50_000_000
    /// Larger images are decoded scaled down to this many pixels per side.
    public static let maxDecodedSide = 4096

    /// Also false if width times height overflows.
    public static func allowsPixels(width: Int, height: Int) -> Bool {
        let (pixels, overflow) = width.multipliedReportingOverflow(by: height)
        return width > 0 && height > 0 && !overflow && pixels <= maxPixels
    }

    /// `base` is the URL of the document the image is in.
    public static func source(of destination: String?, base: URL?) -> ImageSource {
        let trimmed = (destination ?? "").trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .invalid }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme.count > 1 {
            switch scheme {
            case "http", "https": return url.host != nil ? .remote(url) : .invalid
            case "file": return url.isFileURL && !url.path.isEmpty ? .local(url.standardizedFileURL) : .invalid
            default: return .invalid
            }
        }
        guard let base, base.isFileURL else { return .invalid }
        // A path, possibly with a query or fragment ("img.png?raw=true").
        let path = String(trimmed.prefix { $0 != "?" && $0 != "#" })
        let decoded = path.removingPercentEncoding ?? path
        guard !decoded.isEmpty else { return .invalid }
        if decoded.hasPrefix("/") { return .local(URL(fileURLWithPath: decoded).standardizedFileURL) }
        return .local(URL(fileURLWithPath: decoded, relativeTo: base.deletingLastPathComponent()).standardizedFileURL)
    }

    /// The format of `data` by its signature, or nil for anything else.
    public static func format(of data: Data) -> ImageFormat? {
        let head = [UInt8](data.prefix(8))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return .png }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if head.starts(with: Array("GIF87a".utf8)) || head.starts(with: Array("GIF89a".utf8)) { return .gif }
        return nil
    }

    /// The local images of a document, in order, without duplicates.
    public static func localImages(in document: MarkdownDocument, base: URL?) -> [URL] {
        images(in: document, base: base) { if case .local(let url) = $0 { url } else { nil } }
    }

    /// The images from the web of a document, in order, without duplicates.
    public static func remoteImages(in document: MarkdownDocument, base: URL?) -> [URL] {
        images(in: document, base: base) { if case .remote(let url) = $0 { url } else { nil } }
    }

    private static func images(in document: MarkdownDocument, base: URL?, _ pick: (ImageSource) -> URL?) -> [URL] {
        var seen = Set<URL>()
        var out: [URL] = []
        func visit(_ inline: Inline) {
            for span in inline {
                switch span {
                case .image(_, let source):
                    if let url = pick(self.source(of: source, base: base)), seen.insert(url).inserted { out.append(url) }
                case .emphasis(let i), .strong(let i), .strikethrough(let i), .underline(let i), .link(let i, _): visit(i)
                default: break
                }
            }
        }
        func visit(_ nodes: [Node]) {
            for node in nodes {
                switch node {
                case .heading(_, let i), .paragraph(let i): visit(i)
                case .quote(let n), .alert(_, let n): visit(n)
                case .footnotes(let notes): notes.forEach { visit($0.blocks) }
                case .list(_, let items): items.forEach { visit($0.blocks) }
                case .table(let t): (t.header + t.rows.flatMap { $0 }).forEach(visit)
                case .definitions(let defs):
                    defs.forEach {
                        visit($0.term); visit($0.descriptions)
                    }
                case .code, .html, .rule, .math, .diagram, .plain: break
                }
            }
        }
        visit(document.blocks)
        return out
    }

    /// The folder to offer for reading the `unreadable` images of the
    /// document at `document`: their common folder with the document's, but
    /// never one that a document should be able to pick for the user (it
    /// chooses the image paths): the home folder or anything above it, a
    /// folder right below the root, or a hidden folder or ~/Library unless
    /// the document itself is in it. Then only the images below the
    /// document's own folder count. nil if nothing is left to offer.
    public static func folderToOffer(document: URL, unreadable: [URL], home: URL) -> URL? {
        let documentFolder = document.deletingLastPathComponent().standardizedFileURL.pathComponents
        let home = home.standardizedFileURL.pathComponents
        func common(_ images: [URL]) -> [String]? {
            guard !images.isEmpty else { return nil }
            var common = documentFolder
            for url in images {
                let parts = url.standardizedFileURL.deletingLastPathComponent().pathComponents
                common = Array(zip(common, parts).prefix { $0 == $1 }.map(\.0))
            }
            return common
        }
        func acceptable(_ folder: [String]) -> Bool {
            guard folder.count >= 3, !home.starts(with: folder) else { return false }
            if folder.starts(with: home) {
                let below = folder.dropFirst(home.count)
                if below.contains(where: { $0.hasPrefix(".") }) || below.first == "Library" {
                    return folder == documentFolder
                }
            }
            return true
        }
        func url(_ folder: [String]) -> URL { URL(fileURLWithPath: NSString.path(withComponents: folder), isDirectory: true) }
        if let folder = common(unreadable), acceptable(folder) { return url(folder) }
        let below = unreadable.filter { $0.standardizedFileURL.pathComponents.starts(with: documentFolder) }
        if let folder = common(below), acceptable(folder) { return url(folder) }
        return nil
    }
}
