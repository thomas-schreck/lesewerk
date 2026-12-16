import Foundation
import LesewerkCore

// The image fetcher service of lesewerk: the only process of lesewerk with
// network access (sandbox plus network.client, no files). It downloads the
// bytes of one image the user asked for and hands them back; it does not
// decode them (the image decoder service does, without network). Rules:
// RemoteImage.mayFetch for the URL and every redirect, at most
// RemoteImage.maxBytes, RemoteImage.timeout for all of it, no cookies, no
// cache, no credentials.

/// Refuses redirects that RemoteImage.mayFetch refuses, and more than
/// RemoteImage.maxRedirects. One per download; URLSession calls it serially.
final class Redirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private var count = 0

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        count += 1
        guard count <= RemoteImage.maxRedirects, let url = request.url, RemoteImage.mayFetch(url) else { return nil }
        return request
    }

    // Answers no authentication challenge: no stored or typed credentials.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            ? (.performDefaultHandling, nil) : (.cancelAuthenticationChallenge, nil)
    }
}

/// XPC hands the reply block over on its own threads.
final class Reply: @unchecked Sendable {
    let send: (Data?, String?) -> Void
    init(_ send: @escaping (Data?, String?) -> Void) { self.send = send }

    func send(_ result: Result<Data, RemoteImage.Failure>) {
        switch result {
        case .success(let data): send(data, nil)
        case .failure(let failure): send(nil, failure.rawValue)
        }
    }
}

final class Service: NSObject, ImageFetchingService {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = RemoteImage.timeout
        config.timeoutIntervalForResource = RemoteImage.timeout
        config.httpAdditionalHeaders = ["Accept": "image/png, image/jpeg, image/gif"]
        return URLSession(configuration: config)
    }()

    func fetch(_ string: String, reply: @escaping (Data?, String?) -> Void) {
        let reply = Reply(reply)
        guard let url = URL(string: string), RemoteImage.mayFetch(url) else {
            reply.send(nil, RemoteImage.Failure.notAllowed.rawValue)
            return
        }
        // Kept simple: a switch on the awaited result inside the task crashed
        // the region-based isolation checker of the CI toolchain.
        Task { reply.send(await Self.download(url)) }
    }

    private static func download(_ url: URL) async -> Result<Data, RemoteImage.Failure> {
        do {
            let (bytes, response) = try await session.bytes(for: URLRequest(url: url), delegate: Redirects())
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return .failure(.failed)
            }
            if response.expectedContentLength > RemoteImage.maxBytes { return .failure(.tooLarge) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > RemoteImage.maxBytes { return .failure(.tooLarge) }
            }
            return .success(data)
        } catch {
            return .failure(.failed)
        }
    }
}

final class Delegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: ImageFetchingService.self)
        connection.exportedObject = Service()
        connection.resume()
        return true
    }
}

let delegate = Delegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
