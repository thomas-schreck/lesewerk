/// What a key press asks the viewer to do. Counts are already applied.
public enum ViewerCommand: Equatable, Sendable {
    /// Positive scrolls down. Lines are a fixed step, not text lines.
    case scrollLines(Int)
    case scrollHalfPages(Int)
    case scrollPages(Int)
    case top
    case bottom
    case startSearch
    case nextMatch(Int)
    case previousMatch(Int)
    case clearSearch
    case close
}

/// Vim-style keys for reading. Holds the state of multi-key commands: a
/// count prefix ("5j") and the first "g" of "gg".
public struct KeyInterpreter: Sendable {
    private var count = 0
    private var pendingG = false

    public init() {}

    /// `characters` is what the key types without modifiers ("j", "G", "/");
    /// `control` is the Control key. Returns nil for keys the viewer leaves
    /// to the system; those also cancel a pending count or "g".
    public mutating func interpret(_ characters: String, control: Bool = false) -> ViewerCommand? {
        let wasG = pendingG
        pendingG = false
        if !control, characters.count == 1, let digit = characters.first?.wholeNumberValue,
            digit > 0 || count > 0
        {
            count = min(count * 10 + digit, 9999)
            return nil
        }
        let n = max(count, 1)
        count = 0
        if control {
            switch characters {
            case "d": return .scrollHalfPages(n)
            case "u": return .scrollHalfPages(-n)
            case "f": return .scrollPages(n)
            case "b": return .scrollPages(-n)
            case "e": return .scrollLines(n)
            case "y": return .scrollLines(-n)
            default: return nil
            }
        }
        switch characters {
        case "j": return .scrollLines(n)
        case "k": return .scrollLines(-n)
        case " ": return .scrollPages(n)
        case "g":
            if wasG { return .top }
            pendingG = true
            return nil
        case "G": return .bottom
        case "/": return .startSearch
        case "n": return .nextMatch(n)
        case "N": return .previousMatch(n)
        case "\u{1B}": return .clearSearch
        case "q": return .close
        default: return nil
        }
    }
}
