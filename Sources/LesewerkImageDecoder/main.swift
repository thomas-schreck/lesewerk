import Foundation
import LesewerkCore

// The image decoder service of lesewerk. It runs in a sandbox without any
// entitlement: no files, no network. It gets the bytes of one image from
// the app, decodes it with ImageDecoder (ImageIO) and sends back pixels, so
// a flaw in a system image decoder stays in this process. It exits after
// 20 seconds without work, so a later batch of images gets a fresh process.
// (Exiting after every image would be stronger, but launchd delays the
// restart of a service that ran less than 10 seconds: 9 s per image.)

final class Service: NSObject, ImageDecodingService {
    func decode(_ data: Data, reply: @escaping (Data?, Int, Int, Int, Int, String?) -> Void) {
        switch ImageDecoder.decode(data) {
        case .success(let decoded):
            guard let pixels = Bitmap.rgba(of: decoded.image) else {
                reply(nil, 0, 0, 0, 0, ImageDecoder.Failure.unreadable.rawValue)
                return
            }
            reply(pixels, decoded.image.width, decoded.image.height, Int(decoded.size.width), Int(decoded.size.height), nil)
        case .failure(let failure):
            reply(nil, 0, 0, 0, 0, failure.rawValue)
        }
    }
}

// Sendable by hand: XPC calls the handlers on its own threads, and the
// mutable state (connections, idle) is only touched on `queue`.
final class Delegate: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    static let idleExit: DispatchTimeInterval = .seconds(20)
    private let queue = DispatchQueue(label: "lesewerk.imagedecoder.idle")
    private var connections = 0
    private var idle: DispatchWorkItem?

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: ImageDecodingService.self)
        connection.exportedObject = Service()
        queue.sync {
            connections += 1
            idle?.cancel()
        }
        connection.invalidationHandler = { [weak self] in self?.closed() }
        connection.resume()
        return true
    }

    private func closed() {
        queue.async {
            self.connections -= 1
            guard self.connections == 0 else { return }
            let work = DispatchWorkItem { [weak self] in
                if self?.connections == 0 { exit(0) }
            }
            self.idle = work
            self.queue.asyncAfter(deadline: .now() + Self.idleExit, execute: work)
        }
    }
}

let delegate = Delegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
