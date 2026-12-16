import LesewerkCore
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

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        throw CocoaError(.fileWriteNoPermission)
    }
}

@main
struct LesewerkApp: App {
    var body: some Scene {
        DocumentGroup(viewing: MarkdownFile.self) { file in
            Viewer(data: file.document.data, fileURL: file.fileURL)
        }
    }
}
