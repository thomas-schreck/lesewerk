import AppKit
import LesewerkCore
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

    let fileURL: URL?
    var keys = KeyInterpreter()
    private var anchors: [String: Int] = [:]
    private var offset: CGFloat = 0
    private var viewport: CGFloat = 600
    private var contentHeight: CGFloat = 0
    private var noticeTask: Task<Void, Never>?

    private var watcher: FileWatcher?

    init(data: Data, fileURL: URL?) {
        self.fileURL = fileURL
        Task { await load(data) }
        if let fileURL {
            watcher = FileWatcher(url: fileURL) { [weak self] in self?.reload() }
        }
    }

    deinit {
        watcher?.stop()
    }

    private func load(_ data: Data) async {
        let result = await Task.detached(priority: .userInitiated) { () -> Result<MarkdownDocument, MarkdownDocument.LoadError> in
            Result { () throws(MarkdownDocument.LoadError) -> MarkdownDocument in try MarkdownDocument.load(data) }
        }.value
        switch result {
        case .success(let document):
            anchors = headingAnchors(in: document)
            content = .document(document)
        case .failure(.tooLarge(let bytes)):
            let size: (Int) -> String = { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
            content = .failed(L("The file is too large to show (%@, at most %@).", size(bytes), size(MarkdownDocument.maxBytes)))
        }
    }

    /// The file changed on disk: show the new content at the same place and
    /// refresh the search. An unreadable file (mid-save, deleted) keeps the
    /// old content.
    private func reload() {
        guard let fileURL else { return }
        let keep = offset
        Task {
            guard let data = await Task.detached(operation: { try? Data(contentsOf: fileURL) }).value else { return }
            await load(data)
            if !activeQuery.isEmpty {
                matches = document.map { matchingBlocks(in: $0, query: activeQuery) } ?? []
                currentMatch = min(currentMatch, max(matches.count - 1, 0))
            }
            position.scrollTo(y: keep)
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
        case .top: position.scrollTo(edge: .top)
        case .bottom: position.scrollTo(edge: .bottom)
        case .startSearch: searching = true
        case .nextMatch(let n): step(n)
        case .previousMatch(let n): step(-n)
        case .clearSearch: clearSearch()
        case .close: NSApp.keyWindow?.performClose(nil)
        }
    }

    private func scroll(by delta: CGFloat) {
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
        currentMatch = 0
        jump()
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
        withAnimation(.easeOut(duration: 0.15)) {
            position.scrollTo(id: matches[currentMatch], anchor: .top)
        }
    }

    func open(_ destination: String) {
        switch LinkPolicy.target(of: destination, base: fileURL) {
        case .external(let url):
            NSWorkspace.shared.open(url)
        case .markdown(let url):
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        case .anchor(let anchor):
            if let index = anchors[anchor.lowercased()] {
                withAnimation(.easeOut(duration: 0.15)) { position.scrollTo(id: index, anchor: .top) }
            }
        case .blocked:
            NSSound.beep()
            show(L("Link blocked: %@", destination))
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
