/// A cache bounded by total cost (bytes) and by count: inserting past either
/// limit drops the oldest entries first. A value costing more than the whole
/// budget is not kept. Rendered images are kept here, so a document cannot
/// make lesewerk hold gigabytes of them.
public struct CostCache<Key: Hashable, Value> {
    public let costLimit: Int
    public let countLimit: Int
    private var entries: [Key: (value: Value, cost: Int)] = [:]
    private var order: [Key] = []
    public private(set) var totalCost = 0

    public init(costLimit: Int, countLimit: Int) {
        self.costLimit = costLimit
        self.countLimit = countLimit
    }

    public var count: Int { entries.count }

    public subscript(key: Key) -> Value? { entries[key]?.value }

    public mutating func insert(_ value: Value, for key: Key, cost: Int) {
        remove(key)
        guard cost <= costLimit else { return }
        while !order.isEmpty, totalCost + cost > costLimit || entries.count >= countLimit {
            remove(order[0])
        }
        entries[key] = (value, cost)
        order.append(key)
        totalCost += cost
    }

    public mutating func remove(_ key: Key) {
        guard let old = entries.removeValue(forKey: key) else { return }
        totalCost -= old.cost
        order.removeAll { $0 == key }
    }

    public mutating func removeAll() {
        entries = [:]
        order = []
        totalCost = 0
    }
}
