import Foundation

/// Approved spellings can be sent to Gemini. Exclusions only filter local context.
struct VocabularyHints: Sendable {
    var approved: [String] = []
    var ignored: Set<String> = []
}

/// A local, case-insensitive vocabulary. Counts represent distinct completed dictations.
struct VocabularyLibrary: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Identifiable, Sendable {
        enum Status: String, Codable, Sendable { case suggested, learned, ignored }

        var word: String
        var spoken = 0
        var inContext = 0
        var status: Status = .suggested
        var id: String { word.lowercased() }
        var score: Int { spoken + 2 * inContext }
    }

    enum Edit: Equatable {
        case approve(String)
        case rename(String, String)
        case ignore(String)
        case delete(String)
        case clear
    }

    var enabled = false
    private(set) var entries: [String: Entry] = [:]
    static let suggestionLimit = 500

    var usesLearnedWords: Bool {
        enabled && entries.values.contains { $0.status == .learned }
    }

    var ranked: [Entry] {
        entries.values.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.id < $1.id
        }
    }

    var hints: VocabularyHints {
        VocabularyHints(
            approved: usesLearnedWords ? ranked.filter { $0.status == .learned }.map(\.word) : [],
            ignored: Set(entries.values.filter { $0.status == .ignored }.map(\.id))
        )
    }

    /// A term must occur in speech before its spelling can be saved.
    mutating func observe(transcript: String, context: GeminiVocabulary?, personal: [String]) {
        guard enabled, !transcript.isEmpty else { return }
        let excluded = Set(personal.map { $0.lowercased() })
        let nearby = (context?.field ?? []) + (context?.window ?? [])
        let spellings = Dictionary(nearby.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var counted = Set<String>()
        let known = Set(spellings.keys).union(entries.keys)
        for term in VocabularyExtractor.terms(in: transcript, matching: known) {
            let key = term.lowercased()
            guard counted.insert(key).inserted, !excluded.contains(key), entries[key]?.status != .ignored else { continue }
            var entry = entries[key] ?? Entry(word: term)
            entry.spoken += 1
            if let spelling = spellings[key] {
                if entry.status == .suggested && entry.inContext == 0 { entry.word = spelling }
                entry.inContext += 1
            }
            entries[key] = entry
        }
        if entries.count > Self.suggestionLimit {
            for extra in ranked.filter({ $0.status == .suggested }).dropFirst(Self.suggestionLimit) {
                entries.removeValue(forKey: extra.id)
            }
        }
    }

    func canRename(_ key: String, to spelling: String) -> Bool {
        let word = spelling.trimmingCharacters(in: .whitespacesAndNewlines)
        return !word.isEmpty && !word.contains(where: { $0.isNewline || $0 == "," })
            && (key == word.lowercased() || entries[word.lowercased()] == nil)
    }

    mutating func apply(_ edit: Edit) {
        switch edit {
        case .approve(let key):
            guard entries[key]?.status == .suggested else { return }
            entries[key]?.status = .learned
        case .rename(let key, let spelling):
            let word = spelling.trimmingCharacters(in: .whitespacesAndNewlines)
            guard var entry = entries[key], entry.status != .ignored, canRename(key, to: word) else { return }
            entries.removeValue(forKey: key)
            entry.word = word
            entries[entry.id] = entry
        case .ignore(let key):
            guard let entry = entries[key] else { return }
            entries[key] = Entry(word: entry.word, status: .ignored)
        case .delete(let key):
            entries.removeValue(forKey: key)
        case .clear:
            entries.removeAll()
        }
    }

    /// Apply only the user's edits so Settings cannot overwrite new dictations while open.
    func applying(_ edits: [Edit]) -> Self {
        var result = self
        for edit in edits { result.apply(edit) }
        return result
    }
}
