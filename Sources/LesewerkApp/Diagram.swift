import AppKit
import BeautifulMermaid
import LesewerkCore
import SwiftUI

/// Draws Mermaid diagrams off the main thread, one at a time: the layout of
/// a dense diagram near the size limit takes about a second, and a document
/// may hold many.
actor DiagramRenderer {
    static let shared = DiagramRenderer()

    enum Outcome: Sendable {
        case image(CGImage, size: CGSize)
        case failed(String)
    }

    /// Larger diagrams are not drawn: a chain of 2000 nodes is 170,000 pt
    /// tall, and its image would take gigabytes.
    static let maxSide: CGFloat = 8000
    private static let scale: CGFloat = 2

    private var cache: [String: Outcome] = [:]

    func render(_ source: String, dark: Bool) -> Outcome {
        let key = "\(dark ? "D" : "L")|\(source)"
        if let hit = cache[key] { return hit }
        let outcome = draw(source, dark: dark)
        if cache.count > 50 { cache.removeAll() }
        cache[key] = outcome
        return outcome
    }

    private func draw(_ source: String, dark: Bool) -> Outcome {
        var theme: DiagramTheme = dark ? .zincDark : .zincLight
        theme.transparent = true
        let prepared: PreparedDiagram
        do {
            guard let p = try MermaidImageRenderer(theme: theme).prepare(from: source) else {
                return .failed(L("The diagram is empty."))
            }
            prepared = p
        } catch {
            return .failed(L("The diagram could not be drawn: %@", String(describing: error)))
        }
        let bounds = prepared.bounds
        guard bounds.width <= Self.maxSide, bounds.height <= Self.maxSide else {
            return .failed(L("The diagram is too large to draw."))
        }
        let width = Int((bounds.width * Self.scale).rounded(.up))
        let height = Int((bounds.height * Self.scale).rounded(.up))
        guard width > 0, height > 0,
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return .failed(L("The diagram is too large to draw.")) }
        // The library draws with y = 0 at the top; a bitmap context has it at
        // the bottom (its own image renderer misses this flip on macOS).
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: Self.scale, y: -Self.scale)
        ctx.translateBy(x: -bounds.minX, y: -bounds.minY)
        prepared.render(ctx, bounds)
        guard let image = ctx.makeImage() else { return .failed(L("The diagram could not be drawn: %@", "CGContext")) }
        return .image(image, size: bounds.size)
    }
}

/// A "mermaid" code block: the drawn diagram, or its source with the reason
/// it is not drawn.
struct DiagramView: View {
    let source: String
    let ctx: RenderContext
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var loader = Loader()

    @MainActor
    final class Loader: ObservableObject {
        @Published var outcome: DiagramRenderer.Outcome?
        private var key = ""

        func load(_ source: String, dark: Bool) async {
            let key = "\(dark)|\(source)"
            guard key != self.key else { return }
            self.key = key
            outcome = nil
            let result = await DiagramRenderer.shared.render(source, dark: dark)
            if key == self.key { outcome = result }
        }
    }

    var body: some View {
        Group {
            switch loader.outcome {
            case nil:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
            case .image(let image, let size)?:
                ScrollView(.horizontal, showsIndicators: false) {
                    Image(decorative: image, scale: 2)
                        .containerRelativeFrame(.horizontal) { width, _ in max(width, size.width) }
                }
                .accessibilityLabel(source)
            case .failed(let reason)?:
                VStack(alignment: .leading, spacing: 4) {
                    NodeView(node: .code(language: "mermaid", text: source), ctx: ctx)
                    SwiftUI.Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .task(id: colorScheme) { await loader.load(source, dark: colorScheme == .dark) }
    }
}
