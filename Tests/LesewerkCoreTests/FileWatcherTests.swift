import Foundation
import LesewerkCore
import Testing

/// Reloading on save (#3), for both ways editors save.
@Suite(.serialized) struct FileWatcherTests {
    @MainActor final class Counter {
        var count = 0
    }

    private func withFile(_ body: (URL) async throws -> Void) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lesewerk-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("doc.md")
        try Data("one".utf8).write(to: file)
        try await body(file)
    }

    @MainActor private func waitFor(_ counter: Counter, atLeast n: Int) async -> Bool {
        for _ in 0 ..< 60 {
            if counter.count >= n { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    @Test func writeInPlace() async throws {
        try await withFile { file in
            let counter = Counter()
            let watcher = FileWatcher(url: file, debounce: .milliseconds(20)) { counter.count += 1 }
            defer { watcher.stop() }
            try await Task.sleep(for: .milliseconds(100))
            let handle = try FileHandle(forWritingTo: file)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(" two".utf8))
            try handle.close()
            #expect(await waitFor(counter, atLeast: 1))
        }
    }

    @Test func atomicReplaceKeepsWatching() async throws {
        try await withFile { file in
            let counter = Counter()
            let watcher = FileWatcher(url: file, debounce: .milliseconds(20)) { counter.count += 1 }
            defer { watcher.stop() }
            try await Task.sleep(for: .milliseconds(100))
            // Like vim: write a new file, rename it over the old one. Twice,
            // to check that the watch moved to the new file.
            for round in 1 ... 2 {
                try Data("round \(round)".utf8).write(to: file, options: .atomic)
                #expect(await waitFor(counter, atLeast: round))
                try await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    @Test func stopEndsCallbacks() async throws {
        try await withFile { file in
            let counter = Counter()
            let watcher = FileWatcher(url: file, debounce: .milliseconds(20)) { counter.count += 1 }
            try await Task.sleep(for: .milliseconds(100))
            watcher.stop()
            try Data("changed".utf8).write(to: file)
            try await Task.sleep(for: .milliseconds(300))
            #expect(await MainActor.run { counter.count } == 0)
        }
    }
}
