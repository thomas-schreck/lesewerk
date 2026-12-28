import Foundation

/// Bounds the memory of images that are on screen: a view keeps its image
/// even after a cache dropped it. Whoever holds the image holds a lease; the
/// bytes are free again when the last reference to the lease is gone.
public final class MemoryBudget: @unchecked Sendable {
    public final class Lease: Sendable {
        private let budget: MemoryBudget
        private let bytes: Int

        fileprivate init(budget: MemoryBudget, bytes: Int) {
            self.budget = budget
            self.bytes = bytes
        }

        deinit { budget.release(bytes) }
    }

    public let limit: Int
    private let lock = NSLock()
    private var used = 0

    public init(limit: Int) {
        self.limit = limit
    }

    /// nil if fewer than `bytes` are left.
    public func lease(_ bytes: Int) -> Lease? {
        let granted = lock.withLock { () -> Bool in
            guard bytes >= 0, bytes <= limit - used else { return false }
            used += bytes
            return true
        }
        return granted ? Lease(budget: self, bytes: bytes) : nil
    }

    private func release(_ bytes: Int) {
        lock.withLock { used -= bytes }
    }
}
