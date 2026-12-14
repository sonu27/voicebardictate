import Foundation
import Testing
@testable import VoiceBarDictate

@Suite("Vocabulary learning")
struct VocabularyLibraryTests {
    private let context = GeminiVocabulary(dictionary: ["VoiceBar"], field: ["PostgreSQL"], window: ["Kubernetes", "Richard"])

    @Test func learningIsOptInAndDoesNotCollectUnspokenContext() {
        var library = VocabularyLibrary()
        library.observe(transcript: "PostgreSQL", context: context, personal: [])
        #expect(library.entries.isEmpty)
        library.enabled = true
        library.observe(transcript: "", context: context, personal: [])
        #expect(library.entries.isEmpty)
        library.observe(transcript: "postgresql and PostgreSQL with VoiceBar", context: context, personal: ["voicebar"])
        #expect(library.entries.count == 1)
        #expect(library.entries["postgresql"] == .init(word: "PostgreSQL", spoken: 1, inContext: 1))
        #expect(library.hints.approved.isEmpty)
    }

    @Test func contextImprovesRankingAndSpellingWithoutAutomaticApproval() {
        var library = VocabularyLibrary(enabled: true)
        library.observe(transcript: "Docker Docker Postgresql", context: nil, personal: [])
        library.observe(transcript: "docker", context: nil, personal: [])
        library.observe(transcript: "Postgresql", context: context, personal: [])
        #expect(library.ranked.map(\.word) == ["PostgreSQL", "Docker"])
        #expect(library.ranked.first?.inContext == 1)
        #expect(library.entries["docker"]?.spoken == 2)
        #expect(library.hints.approved.isEmpty)
        library.apply(.approve("postgresql"))
        #expect(library.hints.approved == ["PostgreSQL"])
        library.enabled = false
        #expect(library.hints.approved.isEmpty)
        library.observe(transcript: "Docker", context: nil, personal: [])
        #expect(library.entries["docker"]?.spoken == 2)
    }

    @Test func explicitSpellingWinsAndIgnoredWordsStayOut() async {
        var library = VocabularyLibrary(enabled: true)
        library.observe(transcript: "Docker PostgreSQL Kubernetes Richard", context: context, personal: [])
        library.apply(.approve("postgresql"))
        library.apply(.approve("kubernetes"))
        library.apply(.ignore("richard"))
        library.observe(transcript: "Richard", context: context, personal: [])
        #expect(library.entries["richard"]?.status == .ignored)
        let preferences = GeminiPreferences(dictionary: "KUBERNETES", useField: true, useWindow: true)
        let result = preferences.vocabulary(field: "Postgresql Richard", window: ["Richard gRPC"], hints: library.hints)
        #expect(result.dictionary == ["KUBERNETES"])
        #expect(result.learned == ["PostgreSQL"])
        #expect(result.terms == ["KUBERNETES", "PostgreSQL", "gRPC"])
        let fallback = await DictationContext.vocabulary(for: preferences, pid: nil, hints: library.hints)
        #expect(fallback.terms == ["KUBERNETES", "PostgreSQL"])
        library.apply(.delete("richard"))
        #expect(preferences.vocabulary(field: "Richard", hints: library.hints).field == ["Richard"])
    }

    @Test func editsKeepCountsAndPreserveConcurrentDictations() {
        var library = VocabularyLibrary(enabled: true)
        library.observe(transcript: "Postgres", context: nil, personal: [])
        let edits: [VocabularyLibrary.Edit] = [.rename("postgres", " PostgreSQL "), .approve("postgresql")]
        library.observe(transcript: "Postgres Docker", context: nil, personal: [])
        let updated = library.applying(edits)
        #expect(library.entries["postgres"] != nil)
        #expect(updated.entries["postgres"] == nil)
        #expect(updated.entries["postgresql"] == .init(word: "PostgreSQL", spoken: 2, status: .learned))
        #expect(updated.entries["docker"] != nil)
        #expect(updated.applying([.rename("docker", "PostgreSQL"), .rename("docker", "a,b")]) == updated)
        #expect(updated.applying([.clear]).entries.isEmpty)
    }

    @Test func learnedTermsRespectGeminiLimitAndPersonalPriority() {
        let personal = (1...999).map { "Item \($0)" }.joined(separator: ",")
        let preferences = GeminiPreferences(dictionary: personal, useField: true)
        let result = preferences.vocabulary(field: "Richard", hints: .init(approved: ["Docker", "PostgreSQL"]))
        #expect(result.terms.count == 1_000)
        #expect(result.learned == ["Docker"])
        #expect(result.field == [])
    }

    @Test func suggestionLimitPreservesReviewedWords() {
        var library = VocabularyLibrary(enabled: true)
        library.observe(transcript: "Zoë Richard", context: nil, personal: [])
        library.apply(.approve("zoë"))
        library.apply(.ignore("richard"))
        let words = (0...VocabularyLibrary.suggestionLimit).map { index in
            "Code" + String(repeating: "a", count: index / 100) + "B" + String(repeating: "b", count: index / 10 % 10) + "C" + String(repeating: "c", count: index % 10)
        }
        library.observe(transcript: words.joined(separator: " "), context: nil, personal: [])
        #expect(library.entries.count == VocabularyLibrary.suggestionLimit + 2)
        #expect(library.hints.approved == ["Zoë"])
        #expect(library.hints.ignored == ["richard"])
    }

    @Test func savesOnlyWordsAndCountsAcrossLaunches() throws {
        let suite = "VoiceBarDictateTests.learning.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults, loadsDotEnv: false)
        #expect(!store.vocabularyLibrary.enabled)
        var library = VocabularyLibrary(enabled: true)
        library.observe(transcript: "please check Docker gRPC\npassword: SensitiveExample\nhttps://Example.com", context: context, personal: [])
        library.apply(.approve("docker"))
        library.apply(.ignore("grpc"))
        store.vocabularyLibrary = library
        let restored = SettingsStore(defaults: defaults, loadsDotEnv: false).vocabularyLibrary
        #expect(restored == library)
        #expect(restored.entries.count == 2)
        #expect(restored.hints.approved == ["Docker"])
        #expect(restored.hints.ignored == ["grpc"])
        let serialized = String(decoding: try JSONEncoder().encode(restored), as: UTF8.self)
        for fragment in ["please check", "password", "SensitiveExample", "https", "Richard"] {
            #expect(!serialized.contains(fragment))
        }
    }
}
