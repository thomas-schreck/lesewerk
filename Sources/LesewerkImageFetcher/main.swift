import Foundation
import LesewerkCore

// The image fetcher service of lesewerk: the only process of lesewerk with
// network access (sandbox plus network.client, no files). It downloads the
// bytes of one image the user asked for and hands them back; it does not
// decode them (the image decoder service does, without network). Rules:
// RemoteImage.mayFetch for the URL and every redirect, at most
// RemoteImage.maxBytes, RemoteImage.timeout for all of it, no cookies, no
// cache, no credentials.

/// One download: refuses redirects that RemoteImage.mayFetch refuses and
/// more than RemoteImage.maxRedirects, answers no authentication challenge,
/// stops past RemoteImage.maxBytes, and replies once when the task ends.
/// Callbacks, not async/await: the region-based isolation checker of the CI
/// toolchain crashed on the async version. URLSession calls a task's
/// delegate serially, so the state needs no lock.
final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let reply: (Data?, String?) -> Void
    private var data = Data()
    private var redirects = 0
    private var failure: RemoteImage.Failure?

    init(reply: @escaping (Data?, String?) -> Void) { self.reply = reply }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        redirects += 1
        // nil: the redirect response itself ends the task, as a failure below.
        if redirects <= RemoteImage.maxRedirects, let url = request.url, RemoteImage.mayFetch(url) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            failure = .failed
        } else if response.expectedContentLength > RemoteImage.maxBytes {
            failure = .tooLarge
        }
        completionHandler(failure == nil ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        self.data.append(data)
        if self.data.count > RemoteImage.maxBytes {
            failure = .tooLarge
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let failure {
            reply(nil, failure.rawValue)
        } else if error != nil {
            reply(nil, RemoteImage.Failure.failed.rawValue)
        } else {
            reply(data, nil)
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
        guard let url = URL(string: string), RemoteImage.mayFetch(url) else {
            reply(nil, RemoteImage.Failure.notAllowed.rawValue)
            return
        }
        let task = Self.session.dataTask(with: url)
        task.delegate = Download(reply: reply)
        task.resume()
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
