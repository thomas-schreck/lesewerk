import AppKit
import LesewerkCore
import SwiftUI

struct Viewer: View {
    @StateObject private var model: ViewerModel
    @FocusState private var searchFocused: Bool

    init(data: Data, fileURL: URL?) {
        _model = StateObject(wrappedValue: ViewerModel(data: data, fileURL: fileURL))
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
        .background(
            KeyMonitor { characters, control in
                guard let command = model.keys.interpret(characters, control: control) else { return false }
                model.perform(command)
                return true
            }
        )
        .overlay(alignment: .bottom) { bottomBar }
        .onChange(of: model.searching) { _, searching in searchFocused = searching }
    }

    private func documentView(_ document: MarkdownDocument) -> some View {
        let ctx = RenderContext(query: model.activeQuery)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(document.blocks.indices, id: \.self) { index in
                    NodeView(node: document.blocks[index], ctx: ctx)
                        .id(index)
                }
            }
            .scrollTargetLayout()
            .textSelection(.enabled)
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($model.position)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, geometry in
            model.geometryChanged(geometry)
        }
        .environment(
            \.openURL,
            OpenURLAction { url in
                model.open(url.absoluteString.removingPercentEncoding ?? url.absoluteString)
                return .handled
            })
    }

    @ViewBuilder private var bottomBar: some View {
        if model.searching {
            HStack(spacing: 6) {
                SwiftUI.Text("/").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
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
                SwiftUI.Text("/\(model.activeQuery)  " + L("%ld of %ld", model.currentMatch + 1, model.matches.count))
                    .font(.system(.callout, design: .monospaced))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.bar, in: Capsule())
            }
            .padding(10)
        }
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
