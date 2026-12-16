import Dispatch
import Foundation

/// Calls `onChange` (on the main queue, debounced) when the file at `url`
/// changes. Editors save in two ways: writing into the file, or writing a new
/// file and renaming it over the old one (vim, most others). The second
/// replaces the inode the watch is attached to, so after a delete or rename
/// the watch is re-attached to the path.
public final class FileWatcher: @unchecked Sendable {
    private let url: URL
    private let debounce: DispatchTimeInterval
    private let onChange: @MainActor () -> Void
    private let queue = DispatchQueue(label: "lesewerk.filewatcher")
    // Accessed only on `queue`.
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var stopped = false

    public init(url: URL, debounce: DispatchTimeInterval = .milliseconds(150), onChange: @escaping @MainActor () -> Void) {
        self.url = url
        self.debounce = debounce
        self.onChange = onChange
        queue.async { self.attach(retries: 0) }
    }

    public func stop() {
        queue.sync {
            stopped = true
            pending?.cancel()
            source?.cancel()
            source = nil
        }
    }

    deinit {
        source?.cancel()
    }

    private func attach(retries: Int) {
        guard !stopped else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            // Between an editor's delete and its rename the path may be
            // missing for a moment; try for about two seconds.
            if retries < 20 {
                queue.asyncAfter(deadline: .now() + .milliseconds(100)) { self.attach(retries: retries + 1) }
            }
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .revoke], queue: queue)
        source.setEventHandler { [unowned self] in
            let replaced = !source.data.isDisjoint(with: [.delete, .rename, .revoke])
            if replaced {
                source.cancel()
                self.source = nil
                queue.asyncAfter(deadline: .now() + .milliseconds(50)) { self.attach(retries: 0) }
            }
            self.schedule()
        }
        source.setCancelHandler { close(fd) }
        self.source = source
        source.resume()
        if retries > 0 { schedule() }
    }

    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [onChange] in
            Task { @MainActor in onChange() }
        }
        pending = work
        queue.asyncAfter(deadline: .now() + debounce, execute: work)
    }
}
