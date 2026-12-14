import Foundation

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

    func vocabulary(field: String = "", window: [String] = []) -> [String] {
        var terms = Array(personalTerms.prefix(1_000))
        var seen = Set(terms.map { $0.lowercased() })
        let limit = min(1_000, terms.count + 80)
        let sources = (useField ? [field] : []) + (useWindow ? window : [])
        for text in sources {
            for term in VocabularyExtractor.terms(in: text) {
                guard terms.count < limit else { return terms }
                if seen.insert(term.lowercased()).inserted { terms.append(term) }
            }
        }
        return terms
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

    static func terms(in text: String) -> [String] {
        var result: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let string = String(line)
            guard sensitive.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) == nil else { continue }
            for token in line.split(whereSeparator: \.isWhitespace) {
                let word = token.trimmingCharacters(in: edge)
                guard (3...32).contains(word.count), word.first?.isLetter == true, word.last?.isLetter == true,
                      word.allSatisfy({ $0.isLetter || $0 == "_" || $0 == "-" }),
                      !ignored.contains(word.lowercased()),
                      word.contains(where: \.isUppercase) || word.contains("_"),
                      !word.lowercased().hasPrefix("sk-"), !word.hasPrefix("ghp_"),
                      !word.hasPrefix("AIza"), !word.hasPrefix("xox") else { continue }
                result.append(word)
            }
        }
        return result
    }
}
