import Foundation

/// The setup vocabulary in priority order. An automatic source is nil when turned off
/// and empty when it contributed no additional terms.
struct GeminiVocabulary: Equatable, Sendable {
    var dictionary: [String] = []
    var learned: [String] = []
    var field: [String]?
    var window: [String]?

    var terms: [String] { dictionary + learned + (field ?? []) + (window ?? []) }
}

/// Only user-entered settings are persisted. Context is rebuilt once per Gemini session.
struct GeminiPreferences: Codable, Equatable, Sendable {
    var dictionary = ""
    var useField = false
    var useWindow = false
    var smart = false

    var personalTerms: [String] {
        var seen = Set<String>()
        return dictionary.split(whereSeparator: { $0 == "," || $0.isNewline }).compactMap {
            let term = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, seen.insert(term.lowercased()).inserted else { return nil }
            return term
        }
    }

    func vocabulary(field: String = "", window: [String] = [], hints: VocabularyHints = .init()) -> GeminiVocabulary {
        let personal = Array(personalTerms.prefix(1_000))
        var seen = Set(personal.map { $0.lowercased() })
        var vocabulary = GeminiVocabulary(dictionary: personal)
        for word in hints.approved {
            guard seen.count < 1_000 else { break }
            if seen.insert(word.lowercased()).inserted { vocabulary.learned.append(word) }
        }
        let limit = min(1_000, seen.count + 80)

        func collect(_ texts: [String]) -> [String] {
            var added: [String] = []
            for text in texts {
                guard seen.count < limit else { break }
                for term in VocabularyExtractor.terms(in: text) {
                    let key = term.lowercased()
                    if !hints.ignored.contains(key), seen.insert(key).inserted { added.append(term) }
                    if seen.count == limit { return added }
                }
            }
            return added
        }

        if useField { vocabulary.field = collect([field]) }
        if useWindow { vocabulary.window = collect(window) }
        return vocabulary
    }
}

/// Prefer distinctive spelling. Reject entire suspicious tokens before splitting punctuation.
enum VocabularyExtractor {
    private static let ignored: Set<String> = [
        "the", "this", "that", "these", "there", "here", "what", "why", "when", "where", "which",
        "can", "could", "would", "should", "how", "please", "thank", "thanks", "you", "your", "and",
        "for", "with", "from", "have", "are", "was", "will", "not", "yes", "hello", "hey", "let",
        "new", "file", "edit", "view", "help", "search", "open", "close", "send", "reply", "share",
        "check", "copy", "paste", "save", "cancel", "today", "yesterday", "settings", "message", "messages"
    ]
    private static let sensitive = try! NSRegularExpression(
        pattern: #"(?i)\b(password|passcode|secret|token|bearer|authorization|api[ _-]?key|private[ _-]?key|verification code|otp)\b"#
    )
    private static let edge = CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "@/_-"))

    static func terms(in text: String, matching known: Set<String> = []) -> [String] {
        var result: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let string = String(line)
            guard sensitive.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) == nil else { continue }
            for token in line.split(whereSeparator: \.isWhitespace) {
                let word = token.trimmingCharacters(in: edge)
                guard (3...32).contains(word.count), word.first?.isLetter == true, word.last?.isLetter == true,
                      word.allSatisfy({ $0.isLetter || $0 == "_" || $0 == "-" }),
                      !ignored.contains(word.lowercased()),
                      word.contains(where: \.isUppercase) || word.contains("_") || known.contains(word.lowercased()),
                      !word.lowercased().hasPrefix("sk-"), !word.hasPrefix("ghp_"),
                      !word.hasPrefix("AIza"), !word.hasPrefix("xox") else { continue }
                result.append(word)
            }
        }
        return result
    }
}
