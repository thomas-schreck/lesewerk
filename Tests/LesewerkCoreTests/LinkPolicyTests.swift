import Foundation
import LesewerkCore
import Testing

@Suite struct LinkPolicyTests {
    let base = URL(fileURLWithPath: "/docs/project/README.md")

    @Test func webAndMailOpenExternally() {
        #expect(LinkPolicy.target(of: "https://example.org/a", base: base) == .external(URL(string: "https://example.org/a")!))
        #expect(LinkPolicy.target(of: "HTTP://example.org", base: base) == .external(URL(string: "HTTP://example.org")!))
        #expect(LinkPolicy.target(of: "mailto:a@b.c", base: base) == .external(URL(string: "mailto:a@b.c")!))
    }

    @Test func markdownFilesOpenInLesewerk() {
        #expect(LinkPolicy.target(of: "docs/USAGE.md", base: base) == .markdown(URL(fileURLWithPath: "/docs/project/docs/USAGE.md")))
        #expect(LinkPolicy.target(of: "../other.markdown#part", base: base) == .markdown(URL(fileURLWithPath: "/docs/other.markdown")))
        #expect(LinkPolicy.target(of: "My%20Notes.md", base: base) == .markdown(URL(fileURLWithPath: "/docs/project/My Notes.md")))
        #expect(LinkPolicy.target(of: "file:///tmp/x.md", base: base) == .markdown(URL(fileURLWithPath: "/tmp/x.md")))
    }

    /// The app passes links on as written; decoding happens here, and only
    /// for paths and anchors, never for web addresses.
    @Test func webAddressesAreNotDecoded() {
        for link in ["https://a.example/x%2Fy?u=%26z", "https://a.example/%40b.example"] {
            guard case .external(let url) = LinkPolicy.target(of: link, base: base) else {
                Issue.record("expected an external link")
                continue
            }
            #expect(url.absoluteString == link)
        }
        #expect(LinkPolicy.target(of: "#%C3%BCber", base: base) == .anchor("über"))
    }

    @Test func anchors() {
        #expect(LinkPolicy.target(of: "#installation", base: base) == .anchor("installation"))
        #expect(LinkPolicy.target(of: "#", base: base) == .blocked)
    }

    @Test(arguments: [
        "file:///Applications/Calculator.app", "file:///bin/sh", "../tool.command", "script.sh",
        "javascript:alert(1)", "x-apple.systempreferences:com.apple.preference.security", "vnc://host",
        "smb://server/share", "ftp://example.org", "data:text/html,<b>x</b>", "http:no-host", "",
    ])
    func everythingElseIsBlocked(destination: String) {
        #expect(LinkPolicy.target(of: destination, base: base) == .blocked)
    }

    @Test func relativeLinksNeedAFileBase() {
        #expect(LinkPolicy.target(of: "other.md", base: nil) == .blocked)
    }
}

/// A link that shows one address and leads to another is asked about
/// (security review, issue #28).
@Suite struct DeceptiveLinkTests {
    @Test(arguments: [
        ("https://bank.example", "https://evil.example"),
        ("www.bank.example", "https://evil.example/login"),
        ("bank.example/login", "http://bank.example.evil.example"),
        ("https://a.example", "http://b.example"),
    ])
    func differentHostAsks(text: String, destination: String) {
        #expect(LinkPolicy.isDeceptive(text: text, destination: destination))
    }

    @Test(arguments: [
        ("https://bank.example/a", "https://bank.example/b"),
        ("www.bank.example", "https://bank.example"),
        ("Bank.Example", "https://bank.example."),
        ("our bank", "https://evil.example"),
        ("Docs", "https://docs.example"),
        ("1.5", "https://evil.example"),
        ("https://a.example", "mailto:a@b.example"),
        ("https://a.example", "other.md"),
    ])
    func sameHostOrNoAddressDoesNot(text: String, destination: String) {
        #expect(!LinkPolicy.isDeceptive(text: text, destination: destination))
    }
}
