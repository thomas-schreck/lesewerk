import LesewerkCore
import Testing

@Suite struct KeyInterpreterTests {
    private func run(_ keys: [(String, Bool)]) -> [ViewerCommand] {
        var k = KeyInterpreter()
        return keys.compactMap { k.interpret($0.0, control: $0.1) }
    }

    @Test func singleKeys() {
        #expect(
            run([("j", false), ("k", false), ("G", false), ("/", false), ("q", false)])
                == [.scrollLines(1), .scrollLines(-1), .bottom, .startSearch, .close])
        #expect(
            run([("n", false), ("N", false), ("\u{1B}", false), (" ", false)])
                == [.nextMatch(1), .previousMatch(1), .clearSearch, .scrollPages(1)])
    }

    @Test func controlKeys() {
        #expect(
            run([("d", true), ("u", true), ("f", true), ("b", true), ("e", true), ("y", true)])
                == [.scrollHalfPages(1), .scrollHalfPages(-1), .scrollPages(1), .scrollPages(-1), .scrollLines(1), .scrollLines(-1)])
        #expect(run([("j", true)]) == [])
    }

    @Test func ggNeedsTwoPresses() {
        #expect(run([("g", false), ("g", false)]) == [.top])
        #expect(run([("g", false), ("j", false), ("g", false)]) == [.scrollLines(1)])
    }

    @Test func counts() {
        #expect(run([("1", false), ("2", false), ("j", false), ("k", false)]) == [.scrollLines(12), .scrollLines(-1)])
        #expect(run([("3", false), ("d", true)]) == [.scrollHalfPages(3)])
        #expect(run([("0", false), ("j", false)]) == [.scrollLines(1)])
        #expect(run(Array(repeating: ("9", false), count: 10) + [("j", false)]) == [.scrollLines(9999)])
        // An unknown key drops the count.
        #expect(run([("5", false), ("x", false), ("j", false)]) == [.scrollLines(1)])
    }

    @Test func navigationKeys() {
        #expect(
            run([("]", false), ("]", false), ("[", false), ("[", false), ("2", false), ("]", false), ("]", false)])
                == [.nextHeading(1), .previousHeading(1), .nextHeading(2)])
        #expect(run([("h", false), ("3", false), ("l", false)]) == [.scrollColumns(-1), .scrollColumns(3)])
        #expect(run([("?", false), ("t", false)]) == [.startBackwardSearch, .outline])
        // Mixed pairs do nothing; the second key does not start a new pair.
        #expect(run([("]", false), ("[", false), ("j", false)]) == [.scrollLines(1)])
        #expect(run([("g", false), ("]", false), ("]", false)]) == [])
    }
}
