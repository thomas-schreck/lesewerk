import AppKit
import LesewerkCore
import LesewerkRender
import QuickLookUI
import SwiftUI

/// Shows a Markdown file in Quick Look (space in the Finder) the way
/// lesewerk does: the same parser with its limits and the same views. It
/// runs in its own sandboxed process that may read only the previewed
/// file: no images, no network, and links do nothing.
@objc(PreviewViewController)
final class PreviewViewController: NSViewController, QLPreviewingController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    }

    func preparePreviewOfFile(at url: URL) async throws {
        let content = await Task.detached(priority: .userInitiated) { () -> PreviewView.Content in
            // The size first: a huge file is not read just to be refused.
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= MarkdownDocument.maxBytes else { return .tooLarge(size) }
            guard let data = try? Data(contentsOf: url) else { return .unreadable }
            do {
                return .document(try MarkdownDocument.load(data))
            } catch {
                return .tooLarge(data.count)
            }
        }.value
        let host = NSHostingView(rootView: PreviewView(content: content, base: url))
        host.frame = view.bounds
        host.autoresizingMask = [.width, .height]
        view.addSubview(host)
    }
}

struct PreviewView: View {
    enum Content: Sendable {
        case document(MarkdownDocument)
        case tooLarge(Int)
        case unreadable
    }

    let content: Content
    let base: URL

    var body: some View {
        switch content {
        case .document(let document):
            let ctx = RenderContext(query: "", base: base, images: false)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(document.blocks.indices, id: \.self) { index in
                        NodeView(node: document.blocks[index], ctx: ctx)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity)
            }
            .environment(\.openURL, OpenURLAction { _ in .discarded })
        case .tooLarge(let bytes):
            message(
                L(
                    "The file is too large to show (%@, at most %@).",
                    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file),
                    ByteCountFormatter.string(fromByteCount: Int64(MarkdownDocument.maxBytes), countStyle: .file)))
        case .unreadable:
            message(L("The file could not be read."))
        }
    }

    private func message(_ text: String) -> some View {
        SwiftUI.Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
