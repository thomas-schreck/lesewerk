/// What a key press asks the viewer to do. Counts are already applied.
public enum ViewerCommand: Equatable, Sendable {
    /// Positive scrolls down. Lines are a fixed step, not text lines.
    case scrollLines(Int)
    case scrollHalfPages(Int)
    case scrollPages(Int)
    case top
    case bottom
    case startSearch
    /// "?": search towards the top; "n" then also goes up.
    case startBackwardSearch
    /// "]]" and "[[": next and previous heading.
    case nextHeading(Int)
    case previousHeading(Int)
    /// "h" and "l": sideways in wide code blocks and tables. Positive is right.
    case scrollColumns(Int)
    /// "t": the list of headings.
    case outline
    case nextMatch(Int)
    case previousMatch(Int)
    case clearSearch
    case close
}

/// Vim-style keys for reading. Holds the state of multi-key commands: a
/// count prefix ("5j") and the first key of "gg", "]]" and "[[".
public struct KeyInterpreter: Sendable {
    private var count = 0
    private var pending: Character?

    public init() {}

    /// `characters` is what the key types without modifiers ("j", "G", "/");
    /// `control` is the Control key. Returns nil for keys the viewer leaves
    /// to the system; those also cancel a pending count or "g".
    public mutating func interpret(_ characters: String, control: Bool = false) -> ViewerCommand? {
        let first = pending
        pending = nil
        if !control, characters.count == 1, let digit = characters.first?.wholeNumberValue,
            digit > 0 || count > 0
        {
            count = min(count * 10 + digit, 9999)
            return nil
        }
        let n = max(count, 1)
        // A count before the first key of a pair belongs to the pair.
        if !control, ["g", "]", "["].contains(characters), first == nil {
            pending = Character(characters)
            return nil
        }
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
        case "g" where first == "g": return .top
        case "]" where first == "]": return .nextHeading(n)
        case "[" where first == "[": return .previousHeading(n)
        case "h": return .scrollColumns(-n)
        case "l": return .scrollColumns(n)
        case "?": return .startBackwardSearch
        case "t": return .outline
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
