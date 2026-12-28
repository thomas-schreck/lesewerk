import AppKit
import LesewerkCore
import LesewerkRender
import SwiftUI

/// State of one window. An ObservableObject instead of @State: SwiftUI's
/// @State is a macro in this SDK and its plugin is missing from the Command
/// Line Tools (same as in hexwerk).
@MainActor
final class ViewerModel: ObservableObject {
    enum Content {
        case loading
        case failed(String)
        case document(MarkdownDocument)
    }

    @Published var content: Content = .loading
    @Published var position = ScrollPosition(idType: Int.self)
    @Published var searching = false
    @Published var query = ""
    /// The query whose matches are highlighted; set on Return.
    @Published var activeQuery = ""
    @Published var matches: [Int] = []
    @Published var currentMatch = 0
    @Published var notice: String?
    /// "?" searches towards the top; "n" then also goes up.
    @Published var searchBackward = false
    /// Sideways offset of wide code blocks and tables ("h"/"l").
    @Published var column: CGFloat = 0
    @Published var outlineEntries: [OutlineEntry]?
    @Published var outlineSelection = 0
    /// Top-level blocks on screen; the smallest is where "the cursor" is.
    var visibleBlocks: [Int] = []
    /// How far the widest wide block seen so far can scroll sideways.
    var widestOverflow: CGFloat = 0
    /// The folder to allow so the document's images can be read; nil if
    /// there is nothing to ask.
    @Published var imageFolder: URL?
    @Published var imageEpoch = 0
    /// Images from the web load only after the user asks, per window.
    enum RemoteImages { case none, offered, allowed, declined }
    @Published var remoteImages = RemoteImages.none

    let fileURL: URL?
    private let isMarkdown: Bool
    var keys = KeyInterpreter()
    private var anchors: [String: Int] = [:]
    private var offset: CGFloat = 0
    private var viewport: CGFloat = 600
    private var contentHeight: CGFloat = 0
    private var noticeTask: Task<Void, Never>?
    private var folderTask: Task<Void, Never>?

    private var watcher: FileWatcher?

    init(data: Data, isMarkdown: Bool, oversize: Int?, fileURL: URL?) {
        self.isMarkdown = isMarkdown
        self.fileURL = fileURL
        if let oversize {
            showTooLarge(oversize)
        } else {
            Task { await load(data) }
        }
        if let fileURL {
            watcher = FileWatcher(url: fileURL) { [weak self] in self?.reload() }
        }
    }

    deinit {
        watcher?.stop()
    }

    private func load(_ data: Data) async {
        let isMarkdown = isMarkdown
        let result = await Task.detached(priority: .userInitiated) { () -> Result<MarkdownDocument, MarkdownDocument.LoadError> in
            Result { () throws(MarkdownDocument.LoadError) -> MarkdownDocument in
                isMarkdown ? try MarkdownDocument.load(data) : try MarkdownDocument.loadPlain(data)
            }
        }.value
        switch result {
        case .success(let document):
            anchors = headingAnchors(in: document)
            content = .document(document)
            offerImageFolder(for: document)
            if remoteImages == .none || remoteImages == .offered {
                remoteImages = ImagePolicy.remoteImages(in: document, base: fileURL).isEmpty ? .none : .offered
            }
        case .failure(.tooLarge(let bytes)):
            showTooLarge(bytes)
        }
    }

    private func showTooLarge(_ bytes: Int) {
        let size: (Int) -> String = { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
        content = .failed(L("The file is too large to show (%@, at most %@).", size(bytes), size(MarkdownDocument.maxBytes)))
    }

    /// At most one reload runs; changes during it lead to one more after it,
    /// so an editor saving often cannot pile up parses of a slow document.
    private var reloading = false
    private var reloadAgain = false

    /// The file changed on disk: show the new content at the same place and
    /// refresh the search. An unreadable file (mid-save, deleted) keeps the
    /// old content.
    private func reload() {
        guard let fileURL else { return }
        guard !reloading else {
            reloadAgain = true
            return
        }
        reloading = true
        let keep = offset
        Task {
            defer {
                reloading = false
                if reloadAgain {
                    reloadAgain = false
                    reload()
                }
            }
            // The size first, as when opening: a file grown past the limit is not read.
            let read = await Task.detached { () -> (Data?, Int?) in
                let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.intValue ?? 0
                if size > MarkdownDocument.maxBytes { return (nil, size) }
                return (try? Data(contentsOf: fileURL), nil)
            }.value
            if let oversize = read.1 {
                showTooLarge(oversize)
                return
            }
            guard let data = read.0 else { return }
            await load(data)
            if !activeQuery.isEmpty {
                matches = document.map { matchingBlocks(in: $0, query: activeQuery) } ?? []
                currentMatch = min(currentMatch, max(matches.count - 1, 0))
            }
            position.scrollTo(y: keep)
        }
    }

    /// At most this many image folders are opened to find the one to offer.
    /// (An image in another one still opens its folder when it is shown.)
    private nonisolated static let maxImageFolders = 1000

    /// Finds the folder to offer when some local images cannot be read yet;
    /// see ImagePolicy.folderToOffer for which folders are never offered. A
    /// document may name any number of images, so the files are looked at
    /// off the main thread.
    private func offerImageFolder(for document: MarkdownDocument) {
        folderTask?.cancel()
        guard let fileURL else { return }
        folderTask = Task {
            // One image of each folder is enough to open the folder.
            let (images, samples) = await Task.detached(priority: .userInitiated) { () -> ([URL], [URL]) in
                let images = ImagePolicy.localImages(in: document, base: fileURL)
                var folders = Set<String>()
                let samples = images.filter { folders.insert($0.deletingLastPathComponent().path).inserted }
                return (images, Array(samples.prefix(Self.maxImageFolders)))
            }.value
            guard !Task.isCancelled else { return }
            for url in samples { FolderAccess.shared.open(for: url) }
            let folder = await Task.detached(priority: .userInitiated) { () -> URL? in
                let unreadable = images.filter { !FileManager.default.isReadableFile(atPath: $0.path) }
                return ImagePolicy.folderToOffer(document: fileURL, unreadable: unreadable, home: FolderAccess.home)
            }.value
            if !Task.isCancelled { imageFolder = folder }
        }
    }

    func allowImageFolder() {
        guard let folder = imageFolder else { return }
        Task {
            guard await FolderAccess.shared.ask(suggesting: folder) else { return }
            folderTask?.cancel()
            await ImageLoader.shared.forget()
            imageFolder = nil
            imageEpoch += 1
        }
    }

    var document: MarkdownDocument? {
        if case .document(let d) = content { return d }
        return nil
    }

    func geometryChanged(_ geometry: ScrollGeometry) {
        offset = geometry.contentOffset.y
        viewport = geometry.containerSize.height
        contentHeight = geometry.contentSize.height
    }

    func perform(_ command: ViewerCommand) {
        let line: CGFloat = 40
        switch command {
        case .scrollLines(let n): scroll(by: CGFloat(n) * line)
        case .scrollHalfPages(let n): scroll(by: CGFloat(n) * viewport / 2)
        case .scrollPages(let n): scroll(by: CGFloat(n) * max(viewport - line, line))
        case .top:
            jumpTarget = nil
            position.scrollTo(edge: .top)
        case .bottom:
            jumpTarget = nil
            position.scrollTo(edge: .bottom)
        case .startSearch, .startBackwardSearch:
            searchBackward = command == .startBackwardSearch
            searching = true
        case .nextMatch(let n): step(searchBackward ? -n : n)
        case .previousMatch(let n): step(searchBackward ? n : -n)
        case .nextHeading(let n): jumpHeading(by: n)
        case .previousHeading(let n): jumpHeading(by: -n)
        case .scrollColumns(let n): column = min(max(column + CGFloat(n) * 60, 0), widestOverflow)
        case .outline: showOutline()
        case .clearSearch: clearSearch()
        case .close: NSApp.keyWindow?.performClose(nil)
        }
    }

    private func scroll(by delta: CGFloat) {
        jumpTarget = nil
        let maxOffset = max(contentHeight - viewport, 0)
        position.scrollTo(y: min(max(offset + delta, 0), maxOffset))
    }

    func submitSearch() {
        searching = false
        activeQuery = query
        matches = document.map { matchingBlocks(in: $0, query: query) } ?? []
        guard !matches.isEmpty else {
            if !query.isEmpty { show(L("No matches")) }
            return
        }
        // From where the reader is, like Vim: "/" takes the first match from
        // the top block on, "?" the last one above it; both wrap around.
        let top = topBlock
        if searchBackward {
            currentMatch = matches.lastIndex { $0 < top } ?? matches.count - 1
        } else {
            currentMatch = matches.firstIndex { $0 >= top } ?? 0
        }
        jump()
    }

    /// Where the last jump goes. While its animation runs the visible
    /// blocks are not there yet, so a quick second "]]" starts from here.
    private var jumpTarget: Int?

    private var topBlock: Int { jumpTarget ?? visibleBlocks.min() ?? 0 }

    /// The reader scrolled by other means; the last jump no longer counts.
    func scrolledByHand() {
        jumpTarget = nil
    }

    private func jumpHeading(by n: Int) {
        guard let document, let target = LesewerkCore.step(in: outline(of: document).map(\.index), from: topBlock, by: n) else {
            NSSound.beep()
            return
        }
        scrollToBlock(target)
    }

    private func scrollToBlock(_ index: Int) {
        jumpTarget = index
        withAnimation(.easeOut(duration: 0.15)) { position.scrollTo(id: index, anchor: .top) }
    }

    private func showOutline() {
        guard let document else { return }
        let entries = outline(of: document)
        guard !entries.isEmpty else {
            show(L("No headings"))
            return
        }
        outlineSelection = entries.lastIndex { $0.index <= topBlock } ?? 0
        outlineEntries = entries
    }

    /// Keys while the outline is open. Everything else is swallowed so the
    /// document does not move behind it.
    func outlineKey(_ characters: String) {
        guard let entries = outlineEntries else { return }
        switch characters {
        case "j", "\u{F701}": outlineSelection = min(outlineSelection + 1, entries.count - 1)
        case "k", "\u{F700}": outlineSelection = max(outlineSelection - 1, 0)
        case "g": outlineSelection = 0
        case "G": outlineSelection = entries.count - 1
        case "\r", "l": chooseOutline(outlineSelection)
        case "\u{1B}", "q", "t", "h": outlineEntries = nil
        default: break
        }
    }

    func chooseOutline(_ row: Int) {
        guard let entries = outlineEntries, entries.indices.contains(row) else { return }
        outlineEntries = nil
        scrollToBlock(entries[row].index)
    }

    func cancelSearch() {
        searching = false
    }

    func clearSearch() {
        searching = false
        query = ""
        activeQuery = ""
        matches = []
    }

    private func step(_ n: Int) {
        guard !matches.isEmpty else { return }
        currentMatch = ((currentMatch + n) % matches.count + matches.count) % matches.count
        jump()
    }

    private func jump() {
        scrollToBlock(matches[currentMatch])
    }

    func open(_ destination: String) {
        switch LinkPolicy.target(of: destination, base: fileURL) {
        case .external(let url):
            NSWorkspace.shared.open(url)
        case .markdown(let url):
            Task { await openMarkdown(url) }
        case .anchor(let anchor):
            if let index = anchors[anchor.lowercased()] { scrollToBlock(index) }
        case .blocked:
            NSSound.beep()
            show(L("Link blocked: %@", destination))
        }
    }

    func confirmAndOpen(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let to = items.first(where: { $0.name == "to" })?.value else { return }
        let shown = items.first { $0.name == "shown" }?.value ?? ""
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Open this link?")
        alert.informativeText = L("The link shows “%@” but leads to %@.", shown, to)
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: L("Open Link"))
        if alert.runModal() == .alertSecondButtonReturn { open(to) }
    }

    /// Opens a linked Markdown file. If the sandbox does not allow it yet,
    /// a folder the user allowed may (the same grants as for images), or
    /// lesewerk offers its folder under the rules of ImagePolicy.folderToOffer.
    private func openMarkdown(_ url: URL) async {
        if !FileManager.default.isReadableFile(atPath: url.path), let fileURL {
            FolderAccess.shared.open(for: url)
            if !FileManager.default.isReadableFile(atPath: url.path),
                let folder = ImagePolicy.folderToOffer(document: fileURL, unreadable: [url], home: FolderAccess.home)
            {
                guard await FolderAccess.shared.ask(suggesting: folder) else { return }
            }
        }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    func show(_ message: String) {
        notice = message
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { notice = nil }
        }
    }
}
