import AppKit
import LesewerkCore
import LesewerkRender
import SwiftUI

struct Viewer: View {
    @StateObject private var model: ViewerModel
    @FocusState private var searchFocused: Bool
    @AppStorage(TextScale.key) private var textScale = 1.0

    init(data: Data, isMarkdown: Bool, oversize: Int?, fileURL: URL?) {
        _model = StateObject(wrappedValue: ViewerModel(data: data, isMarkdown: isMarkdown, oversize: oversize, fileURL: fileURL))
    }

    var body: some View {
        Group {
            switch model.content {
            case .loading:
                ProgressView(L("Loading…")).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                SwiftUI.Text(message).foregroundStyle(.secondary).padding(40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .document(let document):
                documentView(document)
            }
        }
        .frame(minWidth: 480, minHeight: 360)
        .background(WindowFrameMemory())
        .background(
            KeyMonitor { characters, control in
                if model.outlineEntries != nil {
                    model.outlineKey(characters)
                    return true
                }
                guard let command = model.keys.interpret(characters, control: control) else { return false }
                model.perform(command)
                return true
            }
        )
        .overlay(alignment: .bottom) { bottomBar }
        .overlay(alignment: .topTrailing) {
            if let entries = model.outlineEntries {
                OutlineView(entries: entries, selection: model.outlineSelection) { model.chooseOutline($0) }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let folder = model.imageFolder {
                HStack(spacing: 10) {
                    Image(systemName: "photo")
                    SwiftUI.Text(
                        L(
                            "This document shows images from “%@”.",
                            FolderAccess.display(folder))
                    )
                    .lineLimit(1)
                    .truncationMode(.head)
                    Spacer()
                    Button(L("Allow Folder…")) { model.allowImageFolder() }
                    Button {
                        model.imageFolder = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .help(L("Not now"))
                }
                .font(.callout)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.bar)
            }
            if model.remoteImages == .offered {
                HStack(spacing: 10) {
                    Image(systemName: "network")
                    SwiftUI.Text(L("This document has images from the web. Loading them tells their servers that you opened it."))
                        .lineLimit(2)
                    Spacer()
                    Button(L("Load Images")) { model.remoteImages = .allowed }
                    Button {
                        model.remoteImages = .declined
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .help(L("Not now"))
                }
                .font(.callout)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.bar)
            }
        }
        .onChange(of: model.searching) { _, searching in searchFocused = searching }
    }

    private func documentView(_ document: MarkdownDocument) -> some View {
        let ctx = RenderContext(
            query: model.activeQuery, base: model.fileURL, imageEpoch: model.imageEpoch,
            remoteImages: model.remoteImages == .allowed, scale: TextScale.clamped(textScale),
            column: model.column
        ) { [weak model] overflow in
            if let model, overflow > model.widestOverflow { model.widestOverflow = overflow }
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: document.isPlain ? 0 : 14) {
                ForEach(document.blocks.indices, id: \.self) { index in
                    NodeView(node: document.blocks[index], ctx: ctx)
                        .id(index)
                }
            }
            .scrollTargetLayout()
            .textSelection(.enabled)
            .frame(maxWidth: 760 * ctx.scale, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($model.position)
        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.01) { model.visibleBlocks = $0 }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { model.scrolledByHand() }
        }
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, geometry in
            model.geometryChanged(geometry)
        }
        .environment(
            \.openURL,
            OpenURLAction { url in
                if url.scheme == RenderContext.confirmScheme {
                    model.confirmAndOpen(url)
                } else {
                    // Not decoded: LinkPolicy checked the link as written, and
                    // "%2F" or "%40" decoded can name another host.
                    model.open(url.absoluteString)
                }
                return .handled
            })
    }

    @ViewBuilder private var bottomBar: some View {
        if model.searching {
            HStack(spacing: 6) {
                SwiftUI.Text(model.searchBackward ? "?" : "/").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                TextField(L("Search"), text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                    .focused($searchFocused)
                    .onSubmit { model.submitSearch() }
                    .onExitCommand { model.cancelSearch() }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.bar)
        } else if let notice = model.notice {
            SwiftUI.Text(notice).font(.callout).lineLimit(1)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.bar, in: Capsule()).padding(10)
        } else if !model.matches.isEmpty {
            HStack {
                Spacer()
                SwiftUI.Text(
                    (model.searchBackward ? "?" : "/") + "\(model.activeQuery)  "
                        + L("%ld of %ld", model.currentMatch + 1, model.matches.count)
                )
                .font(.system(.callout, design: .monospaced))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(.bar, in: Capsule())
            }
            .padding(10)
        }
    }
}

/// The headings, to jump to with the keyboard ("t", j/k, Return) or a click.
struct OutlineView: View {
    let entries: [OutlineEntry]
    let selection: Int
    let choose: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries.indices, id: \.self) { row in
                        SwiftUI.Text(entries[row].title.isEmpty ? " " : entries[row].title)
                            .font(.system(size: 13, weight: entries[row].level <= 2 ? .semibold : .regular))
                            .lineLimit(1)
                            .padding(.leading, CGFloat(entries[row].level - 1) * 12)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(row == selection ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                            .onTapGesture { choose(row) }
                            .id(row)
                    }
                }
                .padding(6)
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { _, row in proxy.scrollTo(row) }
        }
        .frame(width: 300)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .shadow(radius: 8)
        .padding(12)
    }
}

/// Key presses for the viewer. A local event monitor rather than SwiftUI's
/// onKeyPress: that one needs focus, and selecting text in the document
/// moves focus into the text. Keys typed into an editable field (the search
/// bar) and keys with ⌘ or ⌥ stay with the system.
struct KeyMonitor: NSViewRepresentable {
    let handle: @MainActor (String, Bool) -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.handle = handle
        return view
    }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.handle = handle
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) {
        view.stop()
    }

    final class MonitorView: NSView {
        var handle: (@MainActor (String, Bool) -> Bool)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let characters = event.charactersIgnoringModifiers ?? ""
                let flags = event.modifierFlags
                let windowNumber = event.windowNumber
                let consumed = MainActor.assumeIsolated { () -> Bool in
                    guard let self, let window = self.window, window.windowNumber == windowNumber,
                        window.attachedSheet == nil,
                        flags.intersection([.command, .option]).isEmpty
                    else { return false }
                    if let text = window.firstResponder as? NSTextView, text.isEditable { return false }
                    return self.handle?(characters, flags.contains(.control)) == true
                }
                return consumed ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

/// Remembers the window frame between launches, one for all documents:
/// DocumentGroup sets no autosave name. AppKit's own autosave is no help, as
/// only one window at a time can hold a name.
struct WindowFrameMemory: NSViewRepresentable {
    func makeNSView(context: Context) -> FrameView { FrameView() }
    func updateNSView(_ view: FrameView, context: Context) {}

    final class FrameView: NSView {
        private static let name = "viewer"
        private static let cascade: CGFloat = 24

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard window != nil else { return }
            // One turn later: SwiftUI sets its own initial size first.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                self.restore(window)
                for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
                    NotificationCenter.default.addObserver(self, selector: #selector(self.save), name: name, object: window)
                }
            }
        }

        private func restore(_ window: NSWindow) {
            // A new tab takes the frame of its group.
            guard (window.tabGroup?.windows.count ?? 1) < 2, window.setFrameUsingName(Self.name) else { return }
            // Not exactly on top of a window that is already open.
            let others = NSApp.windows.filter { $0 !== window && $0.isVisible }.map(\.frame)
            var frame = window.frame
            while others.contains(where: { $0.minX == frame.minX && $0.maxY == frame.maxY }) {
                frame = frame.offsetBy(dx: Self.cascade, dy: -Self.cascade)
            }
            window.setFrame(frame, display: true)
        }

        @objc private func save() {
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            window.saveFrame(usingName: Self.name)
        }
    }
}
