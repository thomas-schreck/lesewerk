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

    private static var cache: [String: Rendered?] = [:]

    /// nil if the TeX has an error or the result is too large.
    static func render(_ tex: String, size: CGFloat, display: Bool) -> Rendered? {
        let key = "\(display ? "D" : "I")\(size)|\(tex)"
        if let hit = cache[key] { return hit }
        var math = MathImage(
            latex: tex, fontSize: size, textColor: .black, labelMode: display ? .display : .text, textAlignment: .left)
        let (error, image, info) = math.asImage()
        var result: Rendered?
        if error == nil, let image, let info, image.size.width <= maxSide, image.size.height <= maxSide {
            image.isTemplate = true
            result = Rendered(image: image, descent: info.descent)
        }
        if cache.count > 500 { cache.removeAll() }
        cache[key] = result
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
        var out = SwiftUI.Text("")
        var run: Inline = []
        func flush() {
            if !run.isEmpty { out = SwiftUI.Text("\(out)\(SwiftUI.Text(attributed(run)))") }
            run = []
        }
        for span in inline {
            guard case .math(let tex, let display) = span else {
                run.append(span)
                continue
            }
            flush()
            if let math = MathRenderer.render(tex, size: size, display: display) {
                let image = SwiftUI.Text(Image(nsImage: math.image).renderingMode(.template)).baselineOffset(-math.descent)
                out = SwiftUI.Text("\(out)\(image)")
            } else {
                run.append(.code(display ? "$$\(tex)$$" : "$\(tex)$"))
            }
        }
        flush()
        return out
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
