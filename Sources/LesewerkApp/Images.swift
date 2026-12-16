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

    /// The user's home folder; in the sandbox NSHomeDirectory() is the
    /// app's container.
    nonisolated static let home: URL = {
        if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }()

    /// A folder's full path, with "~" for the home folder.
    nonisolated static func display(_ folder: URL) -> String {
        let path = folder.standardizedFileURL.path
        let home = Self.home.standardizedFileURL.path
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Takes back every folder the user allowed.
    func removeAll() {
        for url in started.values { url.stopAccessingSecurityScopedResource() }
        started = [:]
        UserDefaults.standard.removeObject(forKey: Self.key)
    }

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
        panel.message = L("lesewerk may read the images and Markdown files in this folder and its subfolders.")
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

    /// Decoded images kept, by bytes: 256 MB, 100 images (one image is at
    /// most 4096 × 4096 pixels, 64 MB).
    private var cache = CostCache<URL, Outcome>(costLimit: 256 << 20, countLimit: 100)

    func load(_ url: URL) async -> Outcome {
        if let hit = cache[url] { return hit }
        let outcome = await decode(url)
        if case .noAccess = outcome { return outcome }
        let cost = if case .image(let image, _) = outcome { image.bytesPerRow * image.height } else { 1 }
        cache.insert(outcome, for: url, cost: cost)
        return outcome
    }

    func forget() { cache.removeAll() }

    /// An image from the web: the fetcher service downloads it, the decoder
    /// service decodes it, as for local images. Only after the user asked.
    func loadRemote(_ url: URL) async -> Outcome {
        if let hit = cache[url] { return hit }
        let outcome: Outcome
        switch await FetcherClient.fetch(url) {
        case .success(let data):
            outcome = await Self.outcome(ImagePolicy.format(of: data) == nil ? .failure(.unsupportedFormat) : DecoderClient.decode(data))
        case .failure(.notAllowed):
            outcome = .failed(L("Only https addresses on the internet are loaded."))
        case .failure(.tooLarge):
            outcome = .failed(L("The image is too large."))
        case .failure(.failed):
            outcome = .failed(L("The image could not be downloaded."))
        }
        let cost = if case .image(let image, _) = outcome { image.bytesPerRow * image.height } else { 1 }
        cache.insert(outcome, for: url, cost: cost)
        return outcome
    }

    /// Reads the file here (only this process may read it) with the cheap
    /// checks that need no decoder, then lets the decoder service decode it.
    private func decode(_ url: URL) async -> Outcome {
        let result: Result<(CGImage, CGSize), ImageDecoder.Failure>
        if let failure = Self.precheck(url) {
            result = .failure(failure)
        } else if let data = try? Data(contentsOf: url) {
            result = ImagePolicy.format(of: data) == nil ? .failure(.unsupportedFormat) : await DecoderClient.decode(data)
        } else {
            result = .failure(.noAccess)
        }
        return Self.outcome(result)
    }

    private static func outcome(_ result: Result<(CGImage, CGSize), ImageDecoder.Failure>) -> Outcome {
        switch result {
        case .success(let (image, size)): return .image(image, size: size)
        case .failure(.noAccess): return .noAccess
        case .failure(.notAFile): return .failed(L("Not a file."))
        case .failure(.tooLarge): return .failed(L("The image is too large."))
        case .failure(.unsupportedFormat): return .failed(L("Only PNG, JPEG and GIF images are shown."))
        case .failure(.unreadable): return .failed(L("The image could not be read."))
        case .failure(.decoderFailed): return .failed(L("The image decoder stopped."))
        }
    }

    private static func precheck(_ url: URL) -> ImageDecoder.Failure? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return .noAccess }
        guard attributes[.type] as? FileAttributeType == .typeRegular else { return .notAFile }
        guard ((attributes[.size] as? NSNumber)?.intValue ?? 0) <= ImagePolicy.maxFileBytes else { return .tooLarge }
        return nil
    }
}

/// Resumes a continuation once, whichever answer of an XPC service comes
/// first (reply, crash, timeout), and closes the connection.
private final class Once<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    let connection: NSXPCConnection

    init(_ continuation: CheckedContinuation<Value, Never>, _ connection: NSXPCConnection) {
        self.continuation = continuation
        self.connection = connection
    }

    func finish(_ result: Value) {
        let c = lock.withLock { () -> CheckedContinuation<Value, Never>? in
            defer { continuation = nil }
            return continuation
        }
        guard let c else { return }
        connection.invalidate()
        c.resume(returning: result)
    }
}

/// Talks to the image fetcher service (LesewerkImageFetcher), one
/// connection per image.
enum FetcherClient {
    static let serviceName = "de.schreck-thomas.lesewerk.ImageFetcher"
    /// A little more than the service's own limit.
    static let timeout: Duration = .seconds(RemoteImage.timeout + 5)

    static func fetch(_ url: URL) async -> Result<Data, RemoteImage.Failure> {
        guard RemoteImage.mayFetch(url) else { return .failure(.notAllowed) }
        return await withCheckedContinuation { continuation in
            let connection = NSXPCConnection(serviceName: serviceName)
            connection.remoteObjectInterface = NSXPCInterface(with: ImageFetchingService.self)
            let once = Once(continuation, connection)
            connection.interruptionHandler = { once.finish(.failure(.failed)) }
            connection.invalidationHandler = { once.finish(.failure(.failed)) }
            connection.resume()
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in once.finish(.failure(.failed)) }
            guard let service = proxy as? ImageFetchingService else {
                once.finish(.failure(.failed))
                return
            }
            service.fetch(url.absoluteString) { data, failure in
                if let data, failure == nil, data.count <= RemoteImage.maxBytes {
                    once.finish(.success(data))
                } else {
                    once.finish(.failure(failure.flatMap(RemoteImage.Failure.init(rawValue:)) ?? .failed))
                }
            }
            Task {
                try? await Task.sleep(for: timeout)
                once.finish(.failure(.failed))
            }
        }
    }
}

/// Talks to the image decoder service (LesewerkImageDecoder), one connection
/// per image. A crash, a timeout or an answer that is not a valid bitmap
/// counts as a failure of this image only.
enum DecoderClient {
    static let serviceName = "de.schreck-thomas.lesewerk.ImageDecoder"
    static let timeout: Duration = .seconds(10)

    static func decode(_ data: Data) async -> Result<(CGImage, CGSize), ImageDecoder.Failure> {
        await withCheckedContinuation { continuation in
            let connection = NSXPCConnection(serviceName: serviceName)
            connection.remoteObjectInterface = NSXPCInterface(with: ImageDecodingService.self)
            let once = Once(continuation, connection)
            connection.interruptionHandler = { once.finish(.failure(.decoderFailed)) }
            connection.invalidationHandler = { once.finish(.failure(.decoderFailed)) }
            connection.resume()
            let proxy = connection.remoteObjectProxyWithErrorHandler { _ in once.finish(.failure(.decoderFailed)) }
            guard let service = proxy as? ImageDecodingService else {
                once.finish(.failure(.decoderFailed))
                return
            }
            service.decode(data) { pixels, width, height, originalWidth, originalHeight, failure in
                if let failure {
                    once.finish(.failure(ImageDecoder.Failure(rawValue: failure) ?? .decoderFailed))
                } else if let pixels, let image = Bitmap.image(rgba: pixels, width: width, height: height),
                    originalWidth >= width, originalHeight >= height,
                    originalWidth.multipliedReportingOverflow(by: originalHeight).partialValue <= ImagePolicy.maxPixels
                {
                    once.finish(.success((image, CGSize(width: originalWidth, height: originalHeight))))
                } else {
                    once.finish(.failure(.decoderFailed))
                }
            }
            Task {
                try? await Task.sleep(for: timeout)
                once.finish(.failure(.decoderFailed))
            }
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

        func loadRemote(_ url: URL) async {
            let key = url.absoluteString
            guard key != self.key else { return }
            self.key = key
            let result = await ImageLoader.shared.loadRemote(url)
            if key == self.key { outcome = result }
        }
    }

    var body: some View {
        switch ImagePolicy.source(of: source, base: ctx.base) {
        case .local(let url):
            content(url).task(id: "\(ctx.imageEpoch)|\(url.path)") { await loader.load(url, epoch: ctx.imageEpoch) }
        case .remote(let url) where ctx.remoteImages:
            content(url).task(id: url.absoluteString) { await loader.loadRemote(url) }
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

/// "Remove Folder Access" in the app menu: images already shown stay
/// until their window reloads; no folder is read again.
struct ImageFolderCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button(L("Remove Folder Access")) {
                FolderAccess.shared.removeAll()
                Task { await ImageLoader.shared.forget() }
            }
        }
    }
}
