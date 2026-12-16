import LesewerkCore
import Testing

/// Caches of rendered images are bounded by bytes (security review, issue #26).
@Suite struct CostCacheTests {
    @Test func dropsOldestPastTheCostLimit() {
        var cache = CostCache<Int, String>(costLimit: 100, countLimit: 10)
        cache.insert("a", for: 1, cost: 40)
        cache.insert("b", for: 2, cost: 40)
        cache.insert("c", for: 3, cost: 40)
        #expect(cache[1] == nil)
        #expect(cache[2] == "b" && cache[3] == "c")
        #expect(cache.totalCost == 80)
    }

    @Test func dropsOldestPastTheCountLimit() {
        var cache = CostCache<Int, Int>(costLimit: 1_000, countLimit: 2)
        for i in 0 ..< 5 { cache.insert(i, for: i, cost: 1) }
        #expect(cache.count == 2)
        #expect(cache[3] == 3 && cache[4] == 4)
    }

    @Test func tooExpensiveIsNotKept() {
        var cache = CostCache<Int, Int>(costLimit: 10, countLimit: 5)
        cache.insert(1, for: 1, cost: 5)
        cache.insert(2, for: 2, cost: 11)
        #expect(cache[2] == nil && cache[1] == 1)
    }

    @Test func replacingAKeyUpdatesTheCost() {
        var cache = CostCache<String, Int>(costLimit: 10, countLimit: 5)
        cache.insert(1, for: "k", cost: 8)
        cache.insert(2, for: "k", cost: 3)
        #expect(cache.totalCost == 3 && cache.count == 1 && cache["k"] == 2)
    }
}
