import LesewerkCore
import LesewerkRender
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let markdown = UTType(importedAs: "net.daringfireball.markdown")
}

/// Read-only document: DocumentGroup(viewing:) gives the open panel, recent
/// files and Finder's "Open With" without any editing machinery. Only the
/// bytes are read here; the size check and parsing happen in the viewer,
/// off the main thread.
struct MarkdownFile: FileDocument {
    static var readableContentTypes: [UTType] { [.markdown, .plainText] }

    let data: Data
    /// False for text files, which are shown as written.
    let isMarkdown: Bool
    /// The size of a file over MarkdownDocument.maxBytes, which is not read.
    let oversize: Int?

    init(configuration: ReadConfiguration) throws {
        // The extension too: another app may declare its own type for ".md".
        isMarkdown =
            configuration.contentType.conforms(to: .markdown)
            || MarkdownDocument.isMarkdown(pathExtension: ((configuration.file.filename ?? "") as NSString).pathExtension)
        // The size first: a huge file is not read into memory just to be refused.
        let size = (configuration.file.fileAttributes[FileAttributeKey.size.rawValue] as? NSNumber)?.intValue ?? 0
        if size > MarkdownDocument.maxBytes {
            data = Data()
            oversize = size
            return
        }
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
        oversize = nil
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        throw CocoaError(.fileWriteNoPermission)
    }
}

@main
struct LesewerkApp: App {
    init() { _ = Updates.controller }

    var body: some Scene {
        DocumentGroup(viewing: MarkdownFile.self) { file in
            Viewer(
                data: file.document.data, isMarkdown: file.document.isMarkdown, oversize: file.document.oversize,
                fileURL: file.fileURL)
        }
        .commands {
            AboutCommands()
            UpdateCommands()
            TextSizeCommands()
            ImageFolderCommands()
        }
    }
}

/// The text size of all windows, remembered between launches.
enum TextScale {
    static let key = "textScale"
    static let range = 0.7 ... 2.0
    static let step = 0.1

    static func clamped(_ value: Double) -> CGFloat {
        CGFloat(min(max(value, range.lowerBound), range.upperBound))
    }
}

struct TextSizeCommands: Commands {
    @AppStorage(TextScale.key) private var textScale = 1.0

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button(L("Bigger")) { set(textScale + TextScale.step) }
                .keyboardShortcut("+")
                .disabled(textScale >= TextScale.range.upperBound)
            Button(L("Smaller")) { set(textScale - TextScale.step) }
                .keyboardShortcut("-")
                .disabled(textScale <= TextScale.range.lowerBound)
            Button(L("Actual Size")) { textScale = 1 }
                .keyboardShortcut("0")
            Divider()
        }
    }

    private func set(_ value: Double) {
        // Rounded so ten steps up and down end exactly at 1.0 again.
        textScale = (Double(TextScale.clamped(value)) * 10).rounded() / 10
    }
}
