import AppKit
import LesewerkCore
import SwiftMath
import SwiftUI

/// Typesets TeX with SwiftMath into template images: SwiftUI tints them
/// with the text color, so dark mode and quotes need no extra code.
@MainActor
enum MathRenderer {
    struct Rendered {
        let image: NSImage
        /// Below the baseline, to line the image up with the text.
        let descent: CGFloat
    }

    /// Larger results are shown as source: they would be unreadable and
    /// take a lot of memory (a formula of 1000 characters can be 27000 pt wide).
    static let maxSide: CGFloat = 4000
    /// And at most this area (4000 × 1000 pt): a formula as large as both
    /// limits would be a 64 MB image.
    static let maxArea: CGFloat = 4_000_000

    /// Typeset formulas kept, by bytes: 128 MB, 500 formulas.
    private static var cache = CostCache<String, Rendered?>(costLimit: 128 << 20, countLimit: 500)

    /// nil if the TeX has an error or the result is too large.
    static func render(_ tex: String, size: CGFloat, display: Bool) -> Rendered? {
        let key = "\(display ? "D" : "I")\(size)|\(tex)"
        if let hit = cache[key] { return hit }
        var math = MathImage(
            latex: tex, fontSize: size, textColor: .black, labelMode: display ? .display : .text, textAlignment: .left)
        let (error, image, info) = math.asImage()
        var result: Rendered?
        if error == nil, let image, let info, image.size.width <= maxSide, image.size.height <= maxSide,
            image.size.width * image.size.height <= maxArea
        {
            image.isTemplate = true
            result = Rendered(image: image, descent: info.descent)
        }
        // Estimated as a 2x bitmap of four bytes per pixel.
        let cost = result.map { Int($0.image.size.width * $0.image.size.height) * 16 } ?? 1
        cache.insert(result, for: key, cost: max(cost, 1))
        return result
    }
}

extension RenderContext {
    /// Inline text, with formulas typeset in the line.
    @MainActor
    func text(_ inline: Inline, size: CGFloat) -> SwiftUI.Text {
        guard inline.contains(where: { if case .math = $0 { true } else { false } }) else {
            return SwiftUI.Text(attributed(inline))
        }
        var parts: [SwiftUI.Text] = []
        var run: Inline = []
        func flush() {
            if !run.isEmpty { parts.append(SwiftUI.Text(attributed(run))) }
            run = []
        }
        for span in inline {
            guard case .math(let tex, let display) = span else {
                run.append(span)
                continue
            }
            flush()
            if let math = MathRenderer.render(tex, size: size, display: display) {
                parts.append(SwiftUI.Text(Image(nsImage: math.image).renderingMode(.template)).baselineOffset(-math.descent))
            } else {
                run.append(.code(display ? "$$\(tex)$$" : "$\(tex)$"))
            }
        }
        flush()
        // Joined in pairs, not one after the other: every join nests the
        // texts one level deeper, and SwiftUI resolves them recursively.
        while parts.count > 1 {
            var joined: [SwiftUI.Text] = []
            for i in stride(from: 0, to: parts.count, by: 2) {
                joined.append(i + 1 < parts.count ? SwiftUI.Text("\(parts[i])\(parts[i + 1])") : parts[i])
            }
            parts = joined
        }
        return parts.first ?? SwiftUI.Text("")
    }
}

/// A formula of its own ("$$" lines): centered, scrolls sideways if wide,
/// shown as TeX source if it cannot be typeset.
struct MathBlockView: View {
    let tex: String
    let ctx: RenderContext

    var body: some View {
        if let math = MathRenderer.render(tex, size: ctx.size(17), display: true) {
            ScrollView(.horizontal, showsIndicators: false) {
                Image(nsImage: math.image).renderingMode(.template).padding(.vertical, 4)
                    // Centered while it fits, scrolls from the left edge when wider.
                    .containerRelativeFrame(.horizontal) { width, _ in max(width, math.image.size.width) }
            }
            .accessibilityLabel(tex)
        } else {
            NodeView(node: .code(language: "math", text: tex), ctx: ctx)
        }
    }
}
