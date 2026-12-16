import Foundation
import LesewerkCore
import Testing

/// Seeded mutation fuzzing of the whole parse path. A crash or hang fails
/// the run; the seed printed first reproduces it:
///   LESEWERK_FUZZ_SEED=<n> LESEWERK_FUZZ_SCALE=<k> swift test --filter FuzzTests
/// (Apple's toolchains ship no libFuzzer runtime, so this is a plain test.)
@Suite struct FuzzTests {
    static let corpus = [
        "# H1\n## H2\n\ntext *em* **strong** `code` ~~strike~~ [link](x.md#a) ![img](i.png)\n",
        "> quote\n> > nested\n>\n> - list\n>   1. ordered\n",
        "- [ ] task\n- [x] done\n  - sub\n    ```\n    code\n    ```\n",
        "| a | b |\n|:-|-:|\n| *1* | `2` |\n",
        "Term\n: Definition\n\n<div>html</div>\n\n***\n",
        "[ref]: https://example.org \"t\"\n\n[ref] <https://a.b> &amp; &#x41; \\* \\\n",
        "Setext\n======\n\n    indented code\n\n1) one\n2) two\n",
        "---\ntitle: x\n---\n\n> [!WARNING]\n> careful[^1] https://a.org/(b) me@x.org\n\n[^1]: note\n    more[^1]\n",
    ]
    static let alphabet = Array("*_`~[]()!#>-+|:\\<>&;\n \t1.x[ ]^@w/${}")

    @Test func mutatedCorpusParses() {
        let env = ProcessInfo.processInfo.environment
        let seed = env["LESEWERK_FUZZ_SEED"].flatMap(UInt64.init) ?? UInt64.random(in: 1 ... UInt64.max)
        let scale = env["LESEWERK_FUZZ_SCALE"].flatMap(Int.init) ?? 1
        print("*** lesewerk fuzz: LESEWERK_FUZZ_SEED=\(seed) LESEWERK_FUZZ_SCALE=\(scale)")
        var rng = SplitMix(seed: seed)
        for _ in 0 ..< (300 * scale) {
            var chars = Array(Self.corpus[Int(rng.next() % UInt64(Self.corpus.count))])
            for _ in 0 ..< (1 + Int(rng.next() % 40)) {
                mutate(&chars, &rng)
            }
            let doc = MarkdownDocument.parse(String(chars))
            #expect(maxDepth(doc.blocks) <= MarkdownDocument.maxBlockDepth + 1)
            _ = doc.blocks.map(\.plainText)
            _ = headingAnchors(in: doc)
            _ = matchingBlocks(in: doc, query: "x")
        }
    }

    private func mutate(_ chars: inout [Character], _ rng: inout SplitMix) {
        let pos = chars.isEmpty ? 0 : Int(rng.next() % UInt64(chars.count))
        let ch = Self.alphabet[Int(rng.next() % UInt64(Self.alphabet.count))]
        switch rng.next() % 5 {
        case 0: chars.insert(ch, at: pos)
        case 1: if !chars.isEmpty { chars[pos] = ch }
        case 2: if !chars.isEmpty { chars.remove(at: pos) }
        case 3:  // repeat a run: provokes nesting and long delimiter runs
            chars.insert(contentsOf: repeatElement(ch, count: 1 + Int(rng.next() % 200)), at: pos)
        default:  // duplicate a slice
            let end = min(chars.count, pos + Int(rng.next() % 64))
            chars.insert(contentsOf: chars[pos ..< end], at: pos)
        }
    }
}

/// Small deterministic generator so a seed reproduces a run on any machine.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
