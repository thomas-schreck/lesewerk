import AppKit
import LesewerkCore
import SwiftUI

/// Folders the user allowed lesewerk to read images from. The sandbox only
/// grants the opened file; a folder chosen in an open panel is remembered
/// as a security-scoped bookmark (read-only) in the app's defaults.
@MainActor
final class FolderAccess {
    static let shared = FolderAccess()
    private static let key = "imageFolders"
    private var started: [String: URL] = [:]

    /// Starts access to a remembered folder that contains `url`; true if one does.
    @discardableResult
    func open(for url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if started.keys.contains(where: { path.hasPrefix($0 + "/") }) { return true }
        var bookmarks = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Data] ?? [:]
        for (folder, data) in bookmarks where path.hasPrefix(folder + "/") {
            var stale = false
            guard
                let resolved = try? URL(
                    resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale),
                resolved.startAccessingSecurityScopedResource()
            else {
                bookmarks[folder] = nil
                UserDefaults.standard.set(bookmarks, forKey: Self.key)
                continue
            }
            started[folder] = resolved
            return true
        }
        return false
    }

    /// Asks for a folder, suggesting `folder`; true if the user chose one.
    func ask(suggesting folder: URL) async -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.message = L("lesewerk may read the images in this folder and its subfolders.")
        panel.prompt = L("Allow")
        guard await panel.begin() == .OK, let url = panel.url,
            let data = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
        else { return false }
        var bookmarks = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Data] ?? [:]
        bookmarks[url.standardizedFileURL.path] = data
        UserDefaults.standard.set(bookmarks, forKey: Self.key)
        if url.startAccessingSecurityScopedResource() { started[url.standardizedFileURL.path] = url }
        return true
    }
}

/// Reads and decodes local images off the main thread, with the checks of
/// ImagePolicy before ImageIO sees the data.
actor ImageLoader {
    static let shared = ImageLoader()

    enum Outcome: Sendable {
        case image(CGImage, size: CGSize)
        /// Not readable: the folder needs to be allowed (or the file is missing).
        case noAccess
        case failed(String)
    }

    private var cache: [URL: Outcome] = [:]

    func load(_ url: URL) -> Outcome {
        if let hit = cache[url] { return hit }
        let outcome = decode(url)
        if case .noAccess = outcome { return outcome }
        if cache.count > 100 { cache.removeAll() }
        cache[url] = outcome
        return outcome
    }

    func forget() { cache.removeAll() }

    private func decode(_ url: URL) -> Outcome {
        switch ImageDecoder.decode(url) {
        case .success(let decoded): .image(decoded.image, size: decoded.size)
        case .failure(.noAccess): .noAccess
        case .failure(.notAFile): .failed(L("Not a file."))
        case .failure(.tooLarge): .failed(L("The image is too large."))
        case .failure(.unsupportedFormat): .failed(L("Only PNG, JPEG and GIF images are shown."))
        case .failure(.unreadable): .failed(L("The image could not be read."))
        }
    }
}

/// A paragraph that holds only images: each one drawn, or its alt text with
/// the reason it is not.
struct ImageBlockView: View {
    let alt: String
    let source: String?
    let ctx: RenderContext
    @StateObject private var loader = Loader()

    @MainActor
    final class Loader: ObservableObject {
        @Published var outcome: ImageLoader.Outcome?
        private var key = ""

        func load(_ url: URL, epoch: Int) async {
            let key = "\(epoch)|\(url.path)"
            guard key != self.key else { return }
            self.key = key
            FolderAccess.shared.open(for: url)
            let result = await ImageLoader.shared.load(url)
            if key == self.key { outcome = result }
        }
    }

    var body: some View {
        switch ImagePolicy.source(of: source, base: ctx.base) {
        case .local(let url):
            content(url).task(id: "\(ctx.imageEpoch)|\(url.path)") { await loader.load(url, epoch: ctx.imageEpoch) }
        case .remote:
            placeholder(L("Remote image not loaded: %@", label))
        case .invalid:
            placeholder(L("Image not loaded: %@", label))
        }
    }

    private var label: String { alt.isEmpty ? (source ?? "") : alt }

    @ViewBuilder private func content(_ url: URL) -> some View {
        switch loader.outcome {
        case nil:
            placeholder(label)
        case .image(let image, let size)?:
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: size.width, maxHeight: size.height)
                .accessibilityLabel(alt)
        case .noAccess?:
            placeholder(L("Image not loaded: %@", label))
        case .failed(let reason)?:
            placeholder(L("Image not loaded: %@", label) + " (" + reason + ")")
        }
    }

    private func placeholder(_ text: String) -> some View {
        SwiftUI.Text("▢ " + text).font(.system(size: 13)).foregroundStyle(.secondary)
    }
}

extension Array where Element == Span {
    /// The images, if this inline content is images and white space only.
    var onlyImages: [(alt: String, source: String?)]? {
        var images: [(alt: String, source: String?)] = []
        for span in self {
            switch span {
            case .image(let alt, let source): images.append((alt, source))
            case .text(let s) where s.allSatisfy(\.isWhitespace): continue
            case .lineBreak: continue
            default: return nil
            }
        }
        return images.isEmpty ? nil : images
    }
}
