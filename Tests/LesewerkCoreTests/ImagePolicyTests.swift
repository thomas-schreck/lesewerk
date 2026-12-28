import Foundation
import LesewerkCore
import Testing

/// Local images (#6): what an image points to, and what its bytes are.
@Suite struct ImagePolicyTests {
    let base = URL(fileURLWithPath: "/docs/guide/readme.md")

    @Test func relativeAndAbsolutePaths() {
        #expect(ImagePolicy.source(of: "img/a.png", base: base) == .local(URL(fileURLWithPath: "/docs/guide/img/a.png")))
        #expect(ImagePolicy.source(of: "../b%20c.jpg?raw=true#x", base: base) == .local(URL(fileURLWithPath: "/docs/b c.jpg")))
        #expect(ImagePolicy.source(of: "/tmp/x.gif", base: base) == .local(URL(fileURLWithPath: "/tmp/x.gif")))
        #expect(ImagePolicy.source(of: "file:///tmp/y.png", base: base) == .local(URL(fileURLWithPath: "/tmp/y.png")))
    }

    @Test func remoteAndInvalid() {
        #expect(ImagePolicy.source(of: "https://example.org/p.png", base: base) == .remote(URL(string: "https://example.org/p.png")!))
        for bad in [nil, "", "  ", "data:image/png;base64,AAAA", "javascript:x", "ftp://h/p.png", "http:///p.png", "?x"] {
            #expect(ImagePolicy.source(of: bad, base: base) == .invalid, "\(String(describing: bad))")
        }
        #expect(ImagePolicy.source(of: "a.png", base: nil) == .invalid)
    }

    @Test func formatBySignature() {
        #expect(ImagePolicy.format(of: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0])) == .png)
        #expect(ImagePolicy.format(of: Data([0xFF, 0xD8, 0xFF, 0xE0])) == .jpeg)
        #expect(ImagePolicy.format(of: Data("GIF89a..".utf8)) == .gif)
        // Formats the system could decode but lesewerk does not: TIFF, HEIC, SVG, PDF, WebP.
        for other in [
            Data([0x49, 0x49, 0x2A, 0]), Data("....ftypheic".utf8), Data("<svg".utf8), Data("%PDF-1.7".utf8), Data("RIFF....WEBP".utf8),
            Data(),
        ] {
            #expect(ImagePolicy.format(of: other) == nil)
        }
    }

    /// The decoder service's answer is not trusted; a size that overflows
    /// once passed as small.
    @Test func pixelLimit() {
        #expect(ImagePolicy.allowsPixels(width: 10_000, height: 5_000))
        #expect(!ImagePolicy.allowsPixels(width: 10_000, height: 5_001))
        #expect(!ImagePolicy.allowsPixels(width: 1 << 32, height: 1 << 32))
        #expect(!ImagePolicy.allowsPixels(width: .max, height: 2))
        #expect(!ImagePolicy.allowsPixels(width: -1, height: -1))
        #expect(!ImagePolicy.allowsPixels(width: 0, height: 5))
    }

    @Test func localImagesOfADocument() {
        let doc = MarkdownDocument.parse(
            "![a](a.png) ![r](https://x.org/r.png)\n\n> - *![b](sub/b.png)*\n\n| ![a again](a.png) |\n|---|\n\n`![c](c.png)`\n")
        #expect(
            ImagePolicy.localImages(in: doc, base: base) == [
                URL(fileURLWithPath: "/docs/guide/a.png"), URL(fileURLWithPath: "/docs/guide/sub/b.png"),
            ])
    }

    @Test func localImagesInAlertsAndFootnotes() {
        let doc = MarkdownDocument.parse("> [!NOTE]\n> ![n](n.png)\n\nText[^1]\n\n[^1]: ![f](f.png)\n")
        #expect(
            ImagePolicy.localImages(in: doc, base: base) == [
                URL(fileURLWithPath: "/docs/guide/n.png"), URL(fileURLWithPath: "/docs/guide/f.png"),
            ])
    }
}

/// The document chooses the image paths, so it must not choose which folder
/// the user is asked to allow (security review, issue #27).
@Suite struct FolderOfferTests {
    let home = URL(fileURLWithPath: "/Users/u")
    let doc = URL(fileURLWithPath: "/Users/u/notes/guide/doc.md")

    func offer(_ paths: [String], doc: URL? = nil) -> String? {
        ImagePolicy.folderToOffer(document: doc ?? self.doc, unreadable: paths.map { URL(fileURLWithPath: $0) }, home: home)?.path
    }

    @Test func commonFolderOfDocumentAndImages() {
        #expect(offer(["/Users/u/notes/guide/img/a.png"]) == "/Users/u/notes/guide")
        #expect(offer(["/Users/u/notes/assets/a.png"]) == "/Users/u/notes")
    }

    @Test func neverTheHomeFolderOrAbove() {
        #expect(offer(["/Users/u/.private/a.png"]) == nil)
        #expect(offer(["/Users/u/Documents/a.png"]) == nil)
        #expect(offer(["/etc/a.png"]) == nil)
        #expect(offer(["/Users/u/.private/a.png", "/Users/u/notes/guide/img/b.png"]) == "/Users/u/notes/guide")
    }

    @Test func hiddenFoldersAndLibraryOnlyForTheirOwnDocuments() {
        #expect(offer(["/Users/u/.config/x/a.png"], doc: URL(fileURLWithPath: "/Users/u/.config/doc.md")) == "/Users/u/.config")
        #expect(offer(["/Users/u/.config/x/a.png"], doc: URL(fileURLWithPath: "/Users/u/.config/y/doc.md")) == nil)
        #expect(offer(["/Users/u/Library/Mail/a.png"], doc: URL(fileURLWithPath: "/Users/u/Library/x/doc.md")) == nil)
    }

    @Test func neverRightBelowTheRoot() {
        #expect(offer(["/tmp/b/a.png"], doc: URL(fileURLWithPath: "/tmp/a/doc.md")) == nil)
        #expect(offer(["/Volumes/D/x/a.png"], doc: URL(fileURLWithPath: "/Volumes/D/doc.md")) == "/Volumes/D")
    }
}
