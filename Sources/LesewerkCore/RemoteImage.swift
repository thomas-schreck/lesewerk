import Foundation

/// Rules for images from the web (issue #37). They load only after the user
/// asks for them in a document, and only through the image fetcher service
/// (LesewerkImageFetcher), the one process of lesewerk with network access;
/// the app and the image decoder have none.
public enum RemoteImage {
    /// The same limit as for local images.
    public static let maxBytes = ImagePolicy.maxFileBytes
    /// For the whole download, redirects included.
    public static let timeout: TimeInterval = 15
    public static let maxRedirects = 5

    /// Why a fetch failed, as it crosses the process boundary.
    public enum Failure: String, Error, Sendable {
        case notAllowed, tooLarge, failed
    }

    /// True if lesewerk may fetch `url`, also as the target of a redirect:
    /// https only, no user name or password, and no host on this machine or
    /// the local network by name or address (a document must not make
    /// lesewerk send requests to a router or a local service). A public
    /// name that resolves to a local address is not caught here.
    public static func mayFetch(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
            var host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return false }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host.hasSuffix(".internal")
            || host.hasSuffix(".home.arpa") || !host.contains(".") && !host.contains(":")
        {
            return false
        }
        var v4 = in_addr()
        // inet_aton also takes the short forms ("127.1", "2130706433") that
        // the network stack accepts as addresses.
        if inet_aton(host, &v4) != 0 { return isPublic(UInt32(bigEndian: v4.s_addr)) }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 {
            // Global unicast (2000::/3) only: no loopback, link-local,
            // unique-local, multicast or IPv4-mapped addresses.
            return withUnsafeBytes(of: &v6) { $0[0] & 0xE0 == 0x20 }
        }
        // Not an address: a host name must consist of letters, digits, "-" and ".".
        return host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") }
    }

    private static func isPublic(_ a: UInt32) -> Bool {
        let blocked: [(UInt32, Int)] = [
            (0x0000_0000, 8), (0x0A00_0000, 8), (0x6440_0000, 10), (0x7F00_0000, 8), (0xA9FE_0000, 16),
            (0xAC10_0000, 12), (0xC000_0000, 24), (0xC0A8_0000, 16), (0xC612_0000, 15), (0xE000_0000, 3),
        ]
        return !blocked.contains { net, bits in a >> (32 - bits) == net >> (32 - bits) }
    }
}

/// The interface of the image fetcher service.
@objc public protocol ImageFetchingService {
    /// The bytes at `url`, or the raw value of a RemoteImage.Failure.
    func fetch(_ url: String, reply: @escaping (Data?, String?) -> Void)
}
