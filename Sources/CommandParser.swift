import Foundation

/// The raw, UI-independent result of interpreting one spoken command.
/// Note: this does NOT decide "add new" vs "adjust" — that's the router's job,
/// because only the view knows what's already in the list.
struct ParsedCommand: Equatable {
    enum Operation: Equatable {
        case increase      // add / plus / more
        case decrease      // minus / less / subtract
        case delete        // remove / delete a whole entry
        case explicitNew   // "new" / "create" — always the add page
        case unknown
    }
    var operation: Operation
    var name: String
    var quantity: Int
    var unit: String?
}

/// Abstraction over "turn text into a command". Today: rule-based.
/// Later (Xcode 26 + iOS 26): an on-device Foundation Models parser conforms
/// to this same protocol and swaps in with no UI changes. Async so the LLM fits.
protocol CommandParsing {
    func parse(_ text: String, knownUnits: [String]) async -> ParsedCommand
}

/// Deterministic keyword + word-order parser. Predictable and offline.
struct RuleBasedParser: CommandParsing {

    func parse(_ text: String, knownUnits: [String]) async -> ParsedCommand {
        var tokens = tokenize(text)
        let operation = extractOperation(&tokens)
        let quantity = extractQuantity(&tokens) ?? 1
        let unit = extractUnit(&tokens, knownUnits: knownUnits)
        let name = cleanName(tokens)
        return ParsedCommand(operation: operation, name: name, quantity: quantity, unit: unit)
    }

    // MARK: - Vocabulary

    private static let newWords: Set<String> = ["new", "create"]
    private static let deleteWords: Set<String> = ["remove", "delete", "clear", "discard", "trash"]
    private static let increaseWords: Set<String> = ["add", "plus", "more", "increase", "another", "extra", "bought", "got", "restock", "restocked", "added", "buy"]
    private static let decreaseWords: Set<String> = ["minus", "subtract", "less", "fewer", "decrease", "used", "use", "down", "took", "reduce"]

    private static let fillerWords: Set<String> = ["of", "the", "a", "an", "to", "my", "please", "some", "for", "i", "want", "need", "would", "like", "can", "you", "in", "on", "list", "item", "items", "is", "are", "get", "put", "have"]

    private static let numberWords: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20,
        "couple": 2, "pair": 2, "few": 3, "several": 3, "dozen": 12
    ]

    // MARK: - Steps

    private func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// Finds the operation and removes its keyword. Priority: new > delete > +/-.
    private func extractOperation(_ tokens: inout [String]) -> ParsedCommand.Operation {
        if let i = tokens.firstIndex(where: { Self.newWords.contains($0) }) {
            tokens.remove(at: i); return .explicitNew
        }
        if let i = tokens.firstIndex(where: { Self.deleteWords.contains($0) }) {
            tokens.remove(at: i); return .delete
        }
        if let i = tokens.firstIndex(where: { Self.increaseWords.contains($0) }) {
            tokens.remove(at: i); return .increase
        }
        if let i = tokens.firstIndex(where: { Self.decreaseWords.contains($0) }) {
            tokens.remove(at: i); return .decrease
        }
        return .unknown
    }

    /// First digit-string or number-word becomes the quantity; removed from tokens.
    private func extractQuantity(_ tokens: inout [String]) -> Int? {
        for (i, token) in tokens.enumerated() {
            if let n = Int(token) {
                tokens.remove(at: i); return n
            }
            if let n = Self.numberWords[token] {
                tokens.remove(at: i); return n
            }
        }
        return nil
    }

    /// First token whose singular form matches a known unit; removed from tokens.
    private func extractUnit(_ tokens: inout [String], knownUnits: [String]) -> String? {
        let normalizedKnown = Dictionary(
            knownUnits.map { (Self.singular($0.lowercased()), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for (i, token) in tokens.enumerated() {
            if let match = normalizedKnown[Self.singular(token)] {
                tokens.remove(at: i); return match
            }
        }
        return nil
    }

    private func cleanName(_ tokens: [String]) -> String {
        tokens
            .filter { !Self.fillerWords.contains($0) }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Naive singularization, good enough for household units/items.
    static func singular(_ s: String) -> String {
        if s.hasSuffix("es") && s.count > 4 { return String(s.dropLast(2)) }
        if s.hasSuffix("s") && s.count > 3 { return String(s.dropLast()) }
        return s
    }
}
