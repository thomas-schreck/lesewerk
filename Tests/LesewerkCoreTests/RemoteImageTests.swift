import Foundation
import Testing

@testable import LesewerkCore

/// Which images from the web lesewerk may fetch (issue #37).
@Suite struct RemoteImageTests {
    @Test(arguments: [
        "https://img.shields.io/badge/a-b-green.svg",
        "https://example.org/a.png?x=1",
        "https://8.8.8.8/a.png",
        "https://[2001:4860:4860::8888]/a.png",
        "https://EXAMPLE.org./a.png",
    ])
    func allowed(_ s: String) {
        #expect(RemoteImage.mayFetch(URL(string: s)!))
    }

    @Test(arguments: [
        "http://example.org/a.png",
        "ftp://example.org/a.png",
        "https://user:pw@example.org/a.png",
        "https://localhost/a.png",
        "https://printer.local/a.png",
        "https://router/a.png",
        "https://127.0.0.1/a.png",
        "https://127.1/a.png",
        "https://2130706433/a.png",
        "https://10.1.2.3/a.png",
        "https://172.20.0.1/a.png",
        "https://192.168.1.1/a.png",
        "https://169.254.169.254/latest",
        "https://100.64.0.1/a.png",
        "https://0.0.0.0/a.png",
        "https://224.0.0.1/a.png",
        "https://[::1]/a.png",
        "https://[fe80::1]/a.png",
        "https://[fd00::1]/a.png",
        "https://[::ffff:127.0.0.1]/a.png",
        "https://nas.home.arpa/a.png",
    ])
    func refused(_ s: String) {
        #expect(!RemoteImage.mayFetch(URL(string: s)!))
    }

    @Test func remoteImagesOfADocument() {
        let doc = MarkdownDocument.parse(
            "![a](https://example.org/a.png) ![b](local.png)\n\n> ![c](https://example.org/a.png) ![d](http://x.org/d.png)")
        let base = URL(fileURLWithPath: "/tmp/doc.md")
        #expect(
            ImagePolicy.remoteImages(in: doc, base: base).map(\.absoluteString) == [
                "https://example.org/a.png", "http://x.org/d.png",
            ])
        #expect(ImagePolicy.localImages(in: doc, base: base).map(\.lastPathComponent) == ["local.png"])
    }
}
