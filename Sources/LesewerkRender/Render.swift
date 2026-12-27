import LesewerkCore
import SwiftUI

/// Draws the document model with semantic colors only, so light and dark
/// mode follow the system without any theme code. The model bounds the
/// nesting depth, so these views may recurse.
public struct NodeView: View {
    let node: Node
    let ctx: RenderContext

    public init(node: Node, ctx: RenderContext) {
        self.node = node
        self.ctx = ctx
    }

    public var body: some View {
        switch node {
        case .heading(let level, let inline):
            VStack(alignment: .leading, spacing: 6) {
                let size: CGFloat = [30, 24, 20, 17, 15, 14][level - 1]
                ctx.text(inline, size: ctx.size(size))
                    .font(.system(size: ctx.size(size), weight: .semibold))
                    .padding(.top, level <= 2 ? 10 : 4)
                if level <= 2 { Divider() }
            }
        case .paragraph(let inline):
            if let images = inline.onlyImages {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(images.indices, id: \.self) { i in
                        ImageBlockView(alt: images[i].alt, source: images[i].source, ctx: ctx)
                    }
                }
            } else {
                ctx.text(inline, size: ctx.size(15)).font(.system(size: ctx.size(15))).lineSpacing(3 * ctx.scale)
            }
        case .quote(let nodes):
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color.secondary.opacity(0.4)).frame(width: 3)
                NodesView(nodes: nodes, ctx: ctx).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .list(let tight, let items):
            VStack(alignment: .leading, spacing: tight ? 4 : 10) {
                ForEach(items.indices, id: \.self) { i in
                    ListItemView(item: items[i], ctx: ctx)
                }
            }
        case .code(_, let text), .html(let text):
            ScrollView(.horizontal, showsIndicators: false) {
                SwiftUI.Text(ctx.highlighted(AttributedString(text)))
                    .font(.system(size: ctx.size(13), design: .monospaced))
                    .fixedSize()
                    .padding(12)
            }
            .sideways(ctx)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        case .plain(let text):
            // Monospaced for aligned columns, wrapped for prose; the full
            // width keeps blocks of short lines selectable to the right.
            SwiftUI.Text(ctx.highlighted(AttributedString(text)))
                .font(.system(size: ctx.size(13), design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
        case .math(let tex):
            MathBlockView(tex: tex, ctx: ctx)
        case .diagram(let source):
            DiagramView(source: source, ctx: ctx)
        case .rule:
            Divider().padding(.vertical, 6)
        case .table(let table):
            TableView(table: table, ctx: ctx)
        case .alert(let kind, let nodes):
            AlertView(kind: kind, nodes: nodes, ctx: ctx)
        case .footnotes(let notes):
            VStack(alignment: .leading, spacing: 8) {
                Divider().padding(.vertical, 6)
                ForEach(notes.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        SwiftUI.Text("\(notes[i].number).").monospacedDigit().foregroundStyle(.secondary)
                            .frame(minWidth: 20, alignment: .trailing)
                        NodesView(nodes: notes[i].blocks, ctx: ctx, spacing: 6)
                    }
                    .font(.system(size: ctx.size(13)))
                }
            }
        case .definitions(let definitions):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(definitions.indices, id: \.self) { i in
                    ctx.text(definitions[i].term, size: ctx.size(15)).bold()
                    NodesView(nodes: definitions[i].descriptions, ctx: ctx).padding(.leading, 20)
                }
            }
        }
    }
}

/// GitHub's alert boxes: colored bar, icon and title, then the content.
struct AlertView: View {
    let kind: AlertKind
    let nodes: [Node]
    let ctx: RenderContext

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3)
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: icon).font(.system(size: ctx.size(15), weight: .semibold)).foregroundStyle(color)
                NodesView(nodes: nodes, ctx: ctx)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var color: Color {
        switch kind {
        case .note: .blue
        case .tip: .green
        case .important: .purple
        case .warning: .orange
        case .caution: .red
        }
    }

    private var icon: String {
        switch kind {
        case .note: "info.circle"
        case .tip: "lightbulb"
        case .important: "exclamationmark.bubble"
        case .warning: "exclamationmark.triangle"
        case .caution: "exclamationmark.octagon"
        }
    }

    private var title: String {
        switch kind {
        case .note: L("Note")
        case .tip: L("Tip")
        case .important: L("Important")
        case .warning: L("Warning")
        case .caution: L("Caution")
        }
    }
}

struct NodesView: View {
    let nodes: [Node]
    let ctx: RenderContext
    var spacing: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(nodes.indices, id: \.self) { i in
                NodeView(node: nodes[i], ctx: ctx)
            }
        }
    }
}

struct ListItemView: View {
    let item: ListItem
    let ctx: RenderContext

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group {
                if let checked = item.checked {
                    Image(systemName: checked ? "checkmark.square" : "square")
                } else {
                    SwiftUI.Text(item.marker).monospacedDigit()
                }
            }
            .foregroundStyle(.secondary)
            .frame(minWidth: 20, alignment: .trailing)
            NodesView(nodes: item.blocks, ctx: ctx, spacing: 6)
        }
    }
}

struct TableView: View {
    let table: LesewerkCore.Table
    let ctx: RenderContext

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                row(table.header, bold: true)
                Divider()
                ForEach(table.rows.indices, id: \.self) { i in
                    row(table.rows[i], bold: false)
                        .background(i % 2 == 1 ? Color.secondary.opacity(0.07) : .clear)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
        }
        .sideways(ctx)
    }

    private func row(_ cells: [Inline], bold: Bool) -> some View {
        GridRow {
            ForEach(cells.indices, id: \.self) { c in
                ctx.text(cells[c], size: ctx.size(14))
                    .font(.system(size: ctx.size(14), weight: bold ? .semibold : .regular))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .gridColumnAlignment(alignment(c))
            }
        }
    }

    private func alignment(_ column: Int) -> HorizontalAlignment {
        switch table.alignments[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// Inline spans to AttributedString, plus highlighting of the search term.
public struct RenderContext {
    /// Links whose text is another address than their target (see
    /// LinkPolicy.isDeceptive) are rendered with this scheme; the app asks
    /// before it opens them.
    public static let confirmScheme = "lesewerk-confirm"

    let query: String
    /// The document's URL, for relative image paths.
    var base: URL?
    /// Changes when the user allows a folder, so images load again.
    var imageEpoch = 0
    /// The user asked to load this document's images from the web.
    var remoteImages = false
    /// False in the Quick Look preview: no images at all.
    var images = true
    /// Text size factor (⌘+ / ⌘-), see TextScale.
    public var scale: CGFloat = 1

    func size(_ points: CGFloat) -> CGFloat { (points * scale).rounded() }
    /// Sideways offset for wide blocks ("h"/"l"), shared by all of them.
    var column: CGFloat = 0
    /// Wide blocks report how far they can scroll sideways.
    var reportOverflow: (CGFloat) -> Void = { _ in }

    public init(
        query: String, base: URL?, imageEpoch: Int = 0, remoteImages: Bool = false, images: Bool = true,
        scale: CGFloat = 1, column: CGFloat = 0, reportOverflow: @escaping (CGFloat) -> Void = { _ in }
    ) {
        self.query = query
        self.base = base
        self.imageEpoch = imageEpoch
        self.remoteImages = remoteImages
        self.images = images
        self.scale = scale
        self.column = column
        self.reportOverflow = reportOverflow
    }

    func attributed(_ inline: Inline) -> AttributedString {
        highlighted(build(inline, intent: []))
    }

    func highlighted(_ input: AttributedString) -> AttributedString {
        guard !query.isEmpty else { return input }
        var s = input
        var start = s.startIndex
        while start < s.endIndex,
            let r = s[start...].range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
        {
            s[r].backgroundColor = Color.yellow.opacity(0.6)
            s[r].foregroundColor = .black
            start = r.upperBound
        }
        return s
    }

    private func build(_ inline: Inline, intent: InlinePresentationIntent, strike: Bool = false, underline: Bool = false)
        -> AttributedString
    {
        var out = AttributedString()
        for span in inline {
            switch span {
            case .text(let s):
                out += styled(s, intent, strike, underline)
            case .code(let s):
                var a = styled(s, intent.union(.code), strike, underline)
                a.backgroundColor = Color.secondary.opacity(0.15)
                out += a
            case .emphasis(let i): out += build(i, intent: intent.union(.emphasized), strike: strike, underline: underline)
            case .strong(let i): out += build(i, intent: intent.union(.stronglyEmphasized), strike: strike, underline: underline)
            case .strikethrough(let i): out += build(i, intent: intent, strike: true, underline: underline)
            case .underline(let i): out += build(i, intent: intent, strike: strike, underline: true)
            case .link(let i, let destination):
                var a = build(i, intent: intent, strike: strike, underline: underline)
                // Kept as written; the click goes through LinkPolicy. A link
                // whose text is another address than its target asks first.
                if let destination, LinkPolicy.isDeceptive(text: i.plainText, destination: destination) {
                    var confirm = URLComponents()
                    confirm.scheme = RenderContext.confirmScheme
                    confirm.queryItems = [URLQueryItem(name: "shown", value: i.plainText), URLQueryItem(name: "to", value: destination)]
                    a.link = confirm.url
                } else if let destination, let url = URL(string: destination) {
                    a.link = url
                }
                out += a
            case .image(let alt, let source):
                var a = AttributedString("▢ " + L("Image not loaded: %@", alt.isEmpty ? (source ?? "") : alt))
                a.foregroundColor = .secondary
                out += a
            case .lineBreak:
                out += AttributedString("\n")
            case .footnote(let number, let label):
                var a = AttributedString("[\(number)]")
                a.font = .system(size: size(11))
                a.baselineOffset = 5
                a.link = URL(string: "#fn-" + (label.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))
                out += a
            case .math(let tex, _):
                // Only reached through attributed(); text(_:size:) typesets formulas.
                out += AttributedString(tex)
            }
        }
        return out
    }

    private func styled(_ s: String, _ intent: InlinePresentationIntent, _ strike: Bool, _ underline: Bool) -> AttributedString {
        var a = AttributedString(s)
        if !intent.isEmpty { a.inlinePresentationIntent = intent }
        if strike { a.strikethroughStyle = .single }
        if underline { a.underlineStyle = .single }
        return a
    }
}

extension View {
    /// Follows the shared sideways offset of "h"/"l" and reports how far this
    /// block can scroll, so "l" stops at the widest one.
    func sideways(_ ctx: RenderContext) -> some View {
        scrollPosition(.constant(ScrollPosition(x: ctx.column)))
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentSize.width - $0.containerSize.width }) { _, overflow in
                ctx.reportOverflow(overflow)
            }
    }
}
